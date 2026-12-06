# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## O projeto

Sistema de Reserva de Salas e Laboratórios: um trabalho de **banco de dados** (PostgreSQL) feito por uma dupla em 10 dias. O enunciado original está em `projeto-bd.pdf`; o planejamento (mapa de conhecimento, esquema proposto, cronograma, riscos) está no doc "Projeto 2026.2 — Requisitos de Conhecimento e Estrutura Geral" (https://claude.ai/artifact/Givqb8HDd2U5fCHWmxWsna).

A nota é 50% implementação e 50% prova oral individual. Os dois integrantes precisam conseguir explicar todo o código, então prefira SQL legível e comentado a soluções engenhosas, e explique as decisões ao propor mudanças.

Estado atual: o repositório ainda só tem o enunciado. A estrutura e os comandos abaixo são o plano acordado; siga-os ao criar os arquivos.

## Regra central: a aplicação é só uma "casca"

Toda regra de negócio fica no PostgreSQL (constraints, triggers, functions, views, permissões). A aplicação:

- só chama functions (`criar_reserva`, `cancelar_reserva`) e lê views; nunca toca as tabelas;
- **não** valida conflito de horário, limite de reservas, duração nem capacidade; só repassa ao usuário a mensagem do `RAISE EXCEPTION`;
- escreve SQL à mão com consultas parametrizadas (Python + psycopg). **ORM é proibido.**

São exatamente 4 comandos: agenda de uma sala num dia (`v_agenda_dia`), criar reserva, cancelar reserva, relatório de ocupação mensal por sala (materialized view). Não acrescente funcionalidades.

## Estrutura planejada

```
db/00_extensoes.sql … 09_indices.sql   scripts numerados, rodam em ordem
db/run_all.sql                          recria tudo a partir de um banco vazio
consultas/analiticas.sql                as 5 consultas analíticas comentadas
consultas/explain.sql                   EXPLAIN ANALYZE antes e depois dos índices
demo/sessao_a.sql, sessao_b.sql, roteiro.md   demonstração de concorrência
app/main.py (menu), app/db.py (conexão e chamadas)
docs/                                   DER, normalizacao.md (3FN), prints do EXPLAIN
```

Ordem dos scripts: extensões → tipos (ENUM/DOMAIN) → tabelas → triggers → functions → views → segurança → seed → carga de 10 mil → índices. Mantenha `run_all.sql` funcionando a partir de um banco vazio; é o que garante que o banco sobe no dia da apresentação. Use `\ir` (caminho relativo ao script) em vez de `\i` para que ele rode de qualquer diretório.

## Comandos

```bash
createdb reservas
psql -d reservas -v ON_ERROR_STOP=1 -f db/run_all.sql   # recria o esquema completo
psql -d reservas -f consultas/analiticas.sql
python app/main.py
```

A demo de concorrência roda em dois terminais `psql` em paralelo, com `demo/sessao_a.sql` e `demo/sessao_b.sql` seguindo `demo/roteiro.md`.

## Esquema e decisões que não são óbvias

Tabelas: `usuario`, `sala`, `recurso`, `sala_recurso` (N:N), `reserva`, `log_reserva`.

- **Sobreposição**: `EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')`, com `periodo tstzrange` em limites `[)` e a extensão `btree_gist`. É requisito obrigatório.
- **Cancelar é `UPDATE status`, nunca `DELETE`**: assim o trigger de auditoria registra o evento e o `WHERE status = 'ATIVA'` do EXCLUDE libera o horário.
- **FKs**: `sala_recurso` usa `ON DELETE CASCADE`; `reserva` usa `ON DELETE RESTRICT` para preservar o histórico. Toda escolha de `ON DELETE` precisa de justificativa documentada.
- **Tipos**: ENUM `status_reserva` e `tipo_usuario`; DOMAIN `email` com CHECK de formato.
- **Duração máxima** é um CHECK em `reserva`. **Capacidade** envolve duas tabelas, então não cabe num CHECK: `criar_reserva` compara `participantes` com `sala.capacidade`.
- **Triggers**: (a) AFTER de auditoria que grava em `log_reserva` toda inserção, alteração e cancelamento (`dados_antigos`/`dados_novos` em jsonb); (b) BEFORE de regra: no máximo 3 reservas ativas futuras por usuário.
- **Limite de 3 sob concorrência**: duas sessões podem contar 2 reservas ao mesmo tempo e ambas inserirem. `criar_reserva` deve travar a linha do usuário com `SELECT ... FOR UPDATE` antes de inserir.
- **Erros**: `RAISE EXCEPTION` com mensagens claras em português (com ERRCODE/HINT quando ajudar). Um conflito de horário chega à aplicação como `23P01` (exclusion_violation).
- **Functions**: `criar_reserva`, `cancelar_reserva`, `taxa_ocupacao(sala, mes)`. As que gravam são `SECURITY DEFINER` com `SET search_path` fixo e pertencem ao dono das tabelas.
- **Views**: `v_agenda_dia`, `v_reservas_usuario` e a materialized view `mv_ocupacao_mensal`, que precisa de `REFRESH` antes do relatório (`REFRESH CONCURRENTLY` exige índice único).
- **Segurança**: a role `app_reservas` tem só `EXECUTE` nas functions e `SELECT` nas views, com `REVOKE ALL` nas tabelas. A aplicação conecta com essa role.

## Carga, índices e consultas

- `08_carga_10k.sql` gera pelo menos 10 mil reservas com `generate_series`/`random()`, em faixas de horário fixas por sala para não violar o EXCLUDE. O trigger de limite é desativado só durante a carga, e isso fica documentado.
- O EXCLUDE já cria um índice GiST, então os 2 índices exigidos são outros, por exemplo `reserva(usuario_id, status)` e `reserva(sala_id, lower(periodo))`. Rode o EXPLAIN ANALYZE de referência **antes** de `09_indices.sql`, depois crie os índices, rode `ANALYZE` e compare. Use consultas seletivas para o ganho aparecer.
- As 5 consultas analíticas precisam cobrir, juntas: JOIN, GROUP BY/HAVING, subconsulta, CTE e pelo menos uma window function (ex.: `RANK() OVER`).

## Prioridade quando faltar tempo

Corte escopo da aplicação, nunca das regras no banco: elas são o núcleo da nota.
