# Modelagem: DER e justificativa da 3FN

Requisito 3.1: DER conceitual e lógico, mais a justificativa de que o esquema está na 3FN. Os diagramas são gerados a partir dos arquivos Mermaid [`der_conceitual.mmd`](der_conceitual.mmd) e [`der_logico.mmd`](der_logico.mmd).

## DER conceitual

Entidades e relacionamentos, sem detalhes de implementação. Sala e recurso são N:N, e o relacionamento tem um atributo próprio, `quantidade`.

![DER conceitual](der_conceitual.png)

## DER lógico

As tabelas como estão em [`db/02_tabelas.sql`](../db/02_tabelas.sql). O N:N vira a tabela associativa `sala_recurso`. A linha tracejada indica que `log_reserva.reserva_id` não é FK.

![DER lógico](der_logico.png)

## Por que o esquema está na 3FN

**1FN: todo atributo é atômico.** Não há listas nem grupos repetidos numa coluna. Os recursos de uma sala não ficam numa coluna "recursos" com vários valores: cada par sala/recurso é uma linha de `sala_recurso`. `periodo` é um único valor do tipo `tstzrange`; o Postgres o trata como um valor só, comparado com operadores como `&&`.

**2FN: nenhum atributo depende só de parte da chave.** Isso só pode falhar em tabela com PK composta, e a única é `sala_recurso (sala_id, recurso_id)`. Seu único atributo, `quantidade`, depende do par inteiro: 30 computadores no LAB-01 não é um fato da sala sozinha nem do recurso sozinho. Todas as outras tabelas têm PK simples (`id`), então estão na 2FN automaticamente.

**3FN: nenhum atributo não-chave depende de outro atributo não-chave.** Em cada tabela, os atributos dependem só da chave:

| Tabela | Dependências funcionais |
|---|---|
| `usuario` | `id → nome, email, tipo`; `email` também é chave candidata (UNIQUE) |
| `sala` | `id → codigo, nome, tipo, capacidade`; `codigo` também é chave candidata |
| `recurso` | `id → nome`; `nome` é chave candidata |
| `sala_recurso` | `(sala_id, recurso_id) → quantidade` |
| `reserva` | `id → usuario_id, sala_id, periodo, participantes, status, criada_em` |
| `log_reserva` | `id → reserva_id, operacao, dados_antigos, dados_novos, usuario_db, registrado_em` |

Exemplos de dependências transitivas que o esquema **evita**:
- `reserva` guarda só `sala_id`, não a capacidade nem o nome da sala. Se guardasse, haveria `reserva.id → sala_id → capacidade`, e mudar a capacidade de uma sala exigiria atualizar todas as suas reservas.
- `reserva` guarda só `usuario_id`, não o nome nem o e-mail do usuário.
- O que se mostra junto (nome da sala e do usuário na agenda) é montado com JOIN nas views, sem duplicar dados nas tabelas.

**Observação sobre `log_reserva`.** `dados_antigos` e `dados_novos` são um retrato em jsonb da reserva no momento do evento. Isso é proposital: o log registra o passado e não deve mudar quando a reserva muda depois, então não é redundância a eliminar. `reserva_id` não tem FK para que o log sobreviva à reserva, e porque o trigger AFTER DELETE grava o id de uma linha que já não existe.

## Justificativa de cada ON DELETE

| FK | Regra | Por quê |
|---|---|---|
| `sala_recurso.sala_id → sala` | CASCADE | O vínculo "esta sala tem este recurso" não existe sem a sala, e não é histórico que valha preservar |
| `sala_recurso.recurso_id → recurso` | CASCADE | Idem: se o recurso deixa de existir, o vínculo some junto |
| `reserva.usuario_id → usuario` | RESTRICT | Reservas são histórico (auditoria, relatórios de ocupação). Apagar o usuário apagaria ou deixaria órfão esse histórico; o banco recusa |
| `reserva.sala_id → sala` | RESTRICT | Idem: uma sala que já teve reservas não pode ser apagada |
