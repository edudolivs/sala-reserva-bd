-- 06_seguranca.sql
-- Role da aplicação: app_reservas só pode EXECUTAR as functions e LER as
-- views. Ela não tem nenhum acesso direto às tabelas.
--
-- Por que isso funciona:
--   * As functions de escrita (criar_reserva, cancelar_reserva...) são
--     SECURITY DEFINER (04_functions.sql): rodam com os privilégios do DONO
--     das tabelas, não de quem chama.
--   * Uma view comum também lê as tabelas com os privilégios do DONO da view.
--   Então a aplicação consegue reservar e consultar sem enxergar as tabelas.

SET search_path = reservas, public;

-- Roles valem para o servidor inteiro, não só para este banco. O DROP aqui
-- funciona no run_all.sql porque o 00 já apagou o schema "reservas" e, junto,
-- todos os GRANTs que a role tinha nele.
DROP ROLE IF EXISTS app_reservas;

-- Senha só para uso local (banco de desenvolvimento no Docker).
CREATE ROLE app_reservas LOGIN PASSWORD 'app_reservas';

-- IMPORTANTE: no PostgreSQL toda function nasce com EXECUTE liberado para
-- PUBLIC (isto é, para qualquer role). Sem este REVOKE, qualquer usuário do
-- servidor poderia chamar criar_reserva com os privilégios do dono.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA reservas FROM PUBLIC;

-- USAGE deixa a role "entrar" no schema e enxergar os nomes dos objetos.
-- Sozinho, não dá acesso a nenhum dado.
GRANT USAGE ON SCHEMA reservas TO app_reservas;

-- Deixa explícito: nenhum privilégio nas tabelas.
REVOKE ALL ON ALL TABLES IN SCHEMA reservas FROM app_reservas;

-- Leitura: só as views e a materialized view.
GRANT SELECT ON v_agenda_dia, v_reservas_usuario, mv_ocupacao_mensal TO app_reservas;

-- Escrita e cálculo: só pelas functions. As trigger functions
-- (fn_auditar_reserva, fn_limitar_reservas_ativas) ficam de fora de propósito:
-- elas só rodam disparadas pelos triggers.
GRANT EXECUTE ON FUNCTION
    criar_reserva(integer, integer, timestamptz, timestamptz, integer),
    cancelar_reserva(bigint, integer),
    taxa_ocupacao(integer, date),
    atualizar_ocupacao_mensal()
TO app_reservas;

-- A aplicação pode escrever "v_agenda_dia" em vez de "reservas.v_agenda_dia".
ALTER ROLE app_reservas SET search_path = reservas, public;
