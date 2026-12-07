-- 09_indices.sql
-- Os 2 índices do projeto. A comparação de EXPLAIN ANALYZE antes e depois
-- deles está em consultas/explain.sql.
--
-- Não criamos índice em reserva(sala_id, periodo): o EXCLUDE
-- ex_reserva_sem_conflito já criou um índice GiST nessas colunas.

SET search_path = reservas, public;

-- Uma FK NÃO cria índice sozinha. Sem este índice, buscar as reservas de um
-- usuário lê a tabela inteira (Seq Scan). Ele atende:
--   * a view v_reservas_usuario filtrada por usuário;
--   * a contagem do trigger de limite, que roda a cada nova reserva:
--     WHERE usuario_id = ? AND status = 'ATIVA'.
CREATE INDEX idx_reserva_usuario_status ON reserva (usuario_id, status);

-- log_reserva.reserva_id não tem FK (de propósito, ver 02_tabelas.sql) nem
-- índice. Este índice atende a consulta "histórico de uma reserva".
CREATE INDEX idx_log_reserva_reserva_id ON log_reserva (reserva_id);

ANALYZE reserva;
ANALYZE log_reserva;
