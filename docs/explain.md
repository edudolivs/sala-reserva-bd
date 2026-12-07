# EXPLAIN ANALYZE antes e depois dos índices

Requisito 3.4: criar 2 índices e comparar o EXPLAIN ANALYZE antes e depois deles.

- **Índices** (`db/09_indices.sql`): `idx_reserva_usuario_status` em `reserva (usuario_id, status)` e `idx_log_reserva_reserva_id` em `log_reserva (reserva_id)`.
- **Script** (`consultas/explain.sql`): apaga os índices, roda as consultas, recria os índices e roda de novo, com `ANALYZE` antes de cada medição.
- **Saída completa** (o "print"): [`explain/saida.txt`](explain/saida.txt), num banco recém-criado pelo `run_all.sql`, com 11.576 reservas e 12.723 linhas de log.

Os tempos mudam um pouco a cada execução. O tipo de plano, as linhas e as páginas (buffers) se repetem.

## Consulta 1: reservas ativas de um usuário

```sql
SELECT * FROM reserva WHERE usuario_id = 7 AND status = 'ATIVA';
```

|  | Antes | Depois |
|---|---|---|
| Plano | `Seq Scan on reserva` | `Bitmap Index Scan` em `idx_reserva_usuario_status` + `Bitmap Heap Scan` |
| Linhas lidas e descartadas | 11.414 (`Rows Removed by Filter`) | 0: o índice já entrega só as 162 certas |
| Páginas lidas (buffers) | 132 (a tabela inteira) | 90 (2 do índice + 88 da tabela) |
| Execution Time | 0,403 ms | 0,076 ms (≈ 5× mais rápido) |

Sem índice, o Postgres lê todas as 11.576 reservas e testa o filtro em cada uma. Com o índice composto `(usuario_id, status)`, ele encontra direto as 162 reservas ativas do usuário 7.

O plano é **bitmap**, e não um Index Scan simples. Como 162 linhas estão espalhadas por 88 páginas, o Postgres primeiro marca no bitmap quais páginas têm linhas e depois lê cada página uma vez, em ordem. A redução de páginas é menor que a de tempo porque as reservas de um usuário estão espalhadas pela tabela.

Esse índice também acelera a contagem do trigger de limite (`fn_limitar_reservas_ativas`), que roda a cada nova reserva com o mesmo filtro `usuario_id = ? AND status = 'ATIVA'`.

## Consulta 2: histórico de uma reserva no log

```sql
SELECT * FROM log_reserva WHERE reserva_id = 500;
```

|  | Antes | Depois |
|---|---|---|
| Plano | `Seq Scan on log_reserva` | `Index Scan using idx_log_reserva_reserva_id` |
| Linhas lidas e descartadas | 12.722 | 0 |
| Páginas lidas (buffers) | 545 | 6 |
| Execution Time | 0,518 ms | 0,015 ms (≈ 35× mais rápido) |

A consulta busca 1 linha em 12.723. Sem índice, todas as linhas são lidas. A tabela tem muitas páginas porque guarda os dados antigos e novos em jsonb. Com o índice B-tree, bastam algumas páginas do índice e uma da tabela. O ganho é maior que na consulta 1 porque o filtro é muito mais seletivo (1 linha, contra 162).

## Por que o `ANALYZE` importa

O planejador escolhe entre Seq Scan e índice estimando quantas linhas cada filtro devolve (por exemplo, `rows=169` estimadas contra 162 reais na consulta 1). Essas estimativas vêm das estatísticas que o `ANALYZE` coleta. Sem estatísticas atualizadas depois da carga ou da criação do índice, o Postgres pode estimar errado e ignorar o índice. Por isso o script roda `ANALYZE` antes de cada medição.
