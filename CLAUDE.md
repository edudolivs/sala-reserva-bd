# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## O projeto

Sistema de Reserva de Salas e Laboratórios: um trabalho de **banco de dados** (PostgreSQL) feito por uma dupla em 10 dias. O enunciado original está em `projeto-bd.pdf`; o planejamento (mapa de conhecimento, esquema proposto, cronograma, riscos) está no doc "Projeto 2026.2 — Requisitos de Conhecimento e Estrutura Geral" (https://claude.ai/artifact/Givqb8HDd2U5fCHWmxWsna).

A nota é 50% implementação e 50% prova oral individual. Os dois integrantes precisam conseguir explicar todo o código, então prefira SQL legível e comentado a soluções engenhosas, e explique as decisões ao propor mudanças.

Estado atual: o projeto cobre todos os requisitos do enunciado — banco (`db/00`–`09`), `consultas/`, `demo/`, aplicação (`app/main.py`), `docs/` (DER, 3FN, análise do EXPLAIN) e `README.md` (com o mapa requisito → arquivo). Mudanças daqui em diante são correções ou preparação para a prova oral; prefira sempre o código mais simples que atenda à especificação.

## Regra central: a aplicação é só uma "casca"

Toda regra de negócio fica no PostgreSQL (constraints, triggers, functions, views, permissões). A aplicação:

- só chama functions (`criar_reserva`, `cancelar_reserva`) e lê views; nunca toca as tabelas;
- **não** valida conflito de horário, limite de reservas, duração nem capacidade; só repassa ao usuário a mensagem do `RAISE EXCEPTION`;
- escreve SQL à mão com consultas parametrizadas (Python + psycopg). **ORM é proibido.**

São exatamente 4 comandos: agenda de uma sala num dia (`v_agenda_dia`), criar reserva, cancelar reserva, relatório de ocupação mensal por sala (materialized view). Não acrescente funcionalidades.

## Estrutura

```
docker-compose.yml                      Postgres 17 local
db/00_extensoes.sql … 09_indices.sql   scripts numerados, rodam em ordem
db/run_all.sql                          recria tudo a partir de um banco vazio
consultas/analiticas.sql                as 5 consultas analíticas comentadas
consultas/explain.sql                   EXPLAIN ANALYZE antes e depois dos índices
demo/sessao_a.sql, sessao_b.sql, roteiro.md   demonstração de concorrência
app/main.py                             menu com os 4 comandos (arquivo único, psycopg 3)
docs/der_*.mmd + .png                   DER conceitual e lógico (Mermaid → PNG)
docs/normalizacao.md                    3FN e justificativa dos ON DELETE
docs/explain.md, docs/explain/saida.txt análise e saída do EXPLAIN ANALYZE
```

A aplicação conecta como `app_reservas` com `autocommit=True` e pede sala/usuário/reserva **por id**, porque essa role não lê a tabela `sala` para converter código em id. Os valores digitados vão como texto para o banco (casts no SQL, como `%s::date`), então nem a conversão de tipos é feita no Python. Os erros são exibidos com `e.diag.message_primary` e `message_hint`.

Ordem dos scripts: extensões → tipos (ENUM/DOMAIN) → tabelas → triggers → functions → views → segurança → seed → carga de 10 mil → índices. Mantenha `run_all.sql` funcionando a partir de um banco vazio; é o que garante que o banco sobe no dia da apresentação. Use `\ir` (caminho relativo ao script) em vez de `\i` para que ele rode de qualquer diretório.

## Comandos

Não há PostgreSQL instalado no Mac: o banco roda no Docker (colima), com `postgres:17` definido no `docker-compose.yml`. O banco se chama `reservas`, o usuário é `postgres`/`postgres` (só local), e `./db`, `./consultas` e `./demo` ficam montados em `/db`, `/consultas` e `/demo` dentro do container.

```bash
colima start
docker compose up -d --wait
docker compose exec -T db psql -U postgres -d reservas -f /db/run_all.sql   # recria tudo (DROP SCHEMA reservas CASCADE)
docker compose exec -T db psql -U postgres -d reservas -f /consultas/analiticas.sql
docker compose exec db psql -U postgres -d reservas                         # psql interativo
python3 -m venv .venv && .venv/bin/pip install -r app/requirements.txt      # uma vez
.venv/bin/python app/main.py                                                # aplicação
```

Para regenerar os PNGs do DER: `npx -y @mermaid-js/mermaid-cli@11.4.2 -i docs/der_logico.mmd -o docs/der_logico.png -b white -s 2`. O mermaid-cli precisa de um Chrome sem interface. Se o download automático do puppeteer falhar, baixe o `chrome-headless-shell` manualmente e passe `-p puppeteer.json` com `{"executablePath": "..."}`.

Para regenerar `docs/explain/saida.txt`: rode antes o `run_all.sql`, para os números baterem com `docs/explain.md`, e depois `docker compose exec -T db psql -U postgres -d reservas -f /consultas/explain.sql > docs/explain/saida.txt`.

O `run_all.sql` pode rodar de novo à vontade, porque o `00` apaga e recria o schema `reservas`. Sequences de IDENTITY não voltam com ROLLBACK, então testes não devem fixar ids sem recriar o banco antes.

A demo de concorrência roda em dois terminais `psql` em paralelo (`-f /demo/sessao_a.sql` e `-f /demo/sessao_b.sql`, como `app_reservas`), seguindo `demo/roteiro.md`. A sessão A segura a transação num `\prompt`, que só funciona com `-f` (não com o script na entrada padrão).

## Esquema e decisões que não são óbvias

Tabelas: `usuario`, `sala`, `recurso`, `sala_recurso` (N:N), `reserva`, `log_reserva`. Ficam todas no schema `reservas`; a extensão `btree_gist` fica em `public`. Cada script começa com `SET search_path = reservas, public`.

- **Fuso fixo**: dia, hora e mês são sempre calculados com `AT TIME ZONE 'America/Sao_Paulo'` escrito por extenso (CHECKs, views, `taxa_ocupacao`). Não dependa do timezone da sessão.
- **Nomes de constraints** seguem `pk_`/`fk_`/`uq_`/`ck_`/`ex_` + tabela + regra. `criar_reserva` usa esses nomes (via `GET STACKED DIAGNOSTICS … CONSTRAINT_NAME`) para traduzir violações em mensagens. Se renomear uma constraint, atualize o `CASE` dela.

- **Sobreposição**: `EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')`, com `periodo tstzrange` em limites `[)` e a extensão `btree_gist`. É requisito obrigatório.
- **Cancelar é `UPDATE status`, nunca `DELETE`**: assim o trigger de auditoria registra o evento e o `WHERE status = 'ATIVA'` do EXCLUDE libera o horário.
- **FKs**: `sala_recurso` usa `ON DELETE CASCADE`; `reserva` usa `ON DELETE RESTRICT` para preservar o histórico. Toda escolha de `ON DELETE` precisa de justificativa documentada.
- **Tipos**: ENUM `status_reserva` e `tipo_usuario`; DOMAIN `email` com CHECK de formato.
- **Duração máxima de 4 h** e **horário de funcionamento das 07:00 às 22:00, no mesmo dia** são CHECKs em `reserva` (`ck_reserva_duracao_maxima` e `ck_reserva_horario_funcionamento`). `taxa_ocupacao` usa essas 15 h/dia como denominador. **Capacidade** envolve duas tabelas, então não cabe num CHECK: `criar_reserva` compara `participantes` com `sala.capacidade`.
- **Triggers**: (a) AFTER de auditoria que grava em `log_reserva` toda inserção, alteração e cancelamento (`dados_antigos`/`dados_novos` em jsonb); (b) BEFORE de regra: no máximo 3 reservas ativas futuras por usuário.
- **Limite de 3 sob concorrência**: duas sessões podem contar 2 reservas ao mesmo tempo e ambas inserirem. Por isso o próprio trigger de limite trava a linha do usuário com `SELECT ... FOR UPDATE` antes de contar, o que protege qualquer caminho de INSERT/UPDATE. Isso já foi testado com duas sessões: a 2ª espera e depois falha.
- **`log_reserva.reserva_id` não tem FK** de propósito: o log precisa sobreviver à reserva, e o INSERT do trigger AFTER DELETE falharia. `usuario_db` grava `session_user`, porque dentro de SECURITY DEFINER `current_user` é o dono das functions.
- **Erros**: `RAISE EXCEPTION` com mensagens claras em português (com ERRCODE/HINT quando ajudar). Um conflito de horário chega à aplicação como `23P01` (exclusion_violation).
- **Functions**: `criar_reserva`, `cancelar_reserva`, `taxa_ocupacao(sala, mes)`. As que gravam são `SECURITY DEFINER` com `SET search_path` fixo e pertencem ao dono das tabelas.
- **Views**: `v_agenda_dia`, `v_reservas_usuario` e a materialized view `mv_ocupacao_mensal`, que precisa de `REFRESH` antes do relatório. A aplicação chama `atualizar_ocupacao_mensal()` (SECURITY DEFINER, porque só o dono pode dar REFRESH), que roda `REFRESH CONCURRENTLY` apoiado no índice único `(sala_id, mes)`.
- **Segurança**: a role `app_reservas` tem só `EXECUTE` nas functions e `SELECT` nas views, com `REVOKE ALL` nas tabelas. A aplicação conecta com essa role.

## Carga, índices e consultas

- `08_carga_10k.sql` gera ~11,7 mil reservas com `generate_series`/`random()` (semente fixa `setseed(0.42)`), em faixas fixas de 2 h por sala para não violar o EXCLUDE. A carga fica toda **no passado** (jan–nov/2026), então o trigger de limite não precisa ser desativado (ele ignora reservas não futuras) e nenhum usuário começa com reservas futuras. ~10% são canceladas por `UPDATE`, gerando CANCELAMENTO no log.
- O EXCLUDE já cria um índice GiST em `(sala_id, periodo)`, então os 2 índices exigidos são `reserva(usuario_id, status)` e `log_reserva(reserva_id)`. `consultas/explain.sql` apaga os índices, roda o EXPLAIN ANALYZE de referência, recria-os e compara.
- As 5 consultas analíticas precisam cobrir, juntas: JOIN, GROUP BY/HAVING, subconsulta, CTE e pelo menos uma window function (ex.: `RANK() OVER`).

## Prioridade quando faltar tempo

Corte escopo da aplicação, nunca das regras no banco: elas são o núcleo da nota.
