-- explain.sql
-- Compara o EXPLAIN ANALYZE de 2 consultas ANTES e DEPOIS dos índices do
-- db/09_indices.sql. Rode depois do run_all.sql (o banco precisa da carga):
--
--   docker compose exec -T db psql -U postgres -d reservas < consultas/explain.sql
--
-- O que observar: antes, "Seq Scan" (lê a tabela inteira); depois,
-- "Index Scan" ou "Bitmap Index Scan" usando o índice. Compare as linhas
-- "Execution Time" e "Buffers" (páginas lidas).

SET search_path = reservas, public;

-- 1) Volta ao estado SEM os índices.
DROP INDEX IF EXISTS idx_reserva_usuario_status;
DROP INDEX IF EXISTS idx_log_reserva_reserva_id;
ANALYZE reserva;
ANALYZE log_reserva;

\echo '================ ANTES DOS ÍNDICES ================'

\echo '--- Consulta 1: reservas ativas de um usuário'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM reserva WHERE usuario_id = 7 AND status = 'ATIVA';

\echo '--- Consulta 2: histórico de uma reserva no log'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM log_reserva WHERE reserva_id = 500;

-- 2) Cria os índices (os mesmos comandos do db/09_indices.sql).
CREATE INDEX idx_reserva_usuario_status ON reserva (usuario_id, status);
CREATE INDEX idx_log_reserva_reserva_id ON log_reserva (reserva_id);
ANALYZE reserva;
ANALYZE log_reserva;

\echo '================ DEPOIS DOS ÍNDICES ================'

\echo '--- Consulta 1: reservas ativas de um usuário'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM reserva WHERE usuario_id = 7 AND status = 'ATIVA';

\echo '--- Consulta 2: histórico de uma reserva no log'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM log_reserva WHERE reserva_id = 500;
