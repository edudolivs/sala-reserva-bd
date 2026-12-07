-- sessao_a.sql
-- Sessão A da demonstração de concorrência (siga demo/roteiro.md).
-- Ana Souza (usuário 1) reserva o LAB-01 (sala 7) em 15/03/2027, das 08:00 às
-- 10:00, e SEGURA a transação aberta até você teclar Enter.

\echo 'Sessão A: criando reserva no LAB-01, 08:00-10:00 (ainda SEM COMMIT)'
BEGIN;
SELECT criar_reserva(1, 7, '2027-03-15 08:00-03', '2027-03-15 10:00-03', 10) AS reserva_criada;

\prompt 'Agora rode a sessao B no outro terminal. Quando ela travar, tecle Enter aqui para dar COMMIT. ' pausa

COMMIT;
\echo 'Sessão A: COMMIT feito. Veja o outro terminal.'
