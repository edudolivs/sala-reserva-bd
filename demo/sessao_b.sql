-- sessao_b.sql
-- Sessão B da demonstração de concorrência (siga demo/roteiro.md).
-- Bruno Lima (usuário 2) tenta reservar o MESMO LAB-01 em 15/03/2027, das 09:00
-- às 11:00. O trecho 09:00-10:00 se sobrepõe à reserva da sessão A.

\echo 'Sessão B: tentando reservar o LAB-01, 09:00-11:00... (vai esperar a sessão A)'
BEGIN;
SELECT criar_reserva(2, 7, '2027-03-15 09:00-03', '2027-03-15 11:00-03', 10) AS reserva_criada;
ROLLBACK;
\echo 'Sessão B: fim.'
