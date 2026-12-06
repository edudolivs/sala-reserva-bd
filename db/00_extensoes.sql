-- 00_extensoes.sql
-- Extensões, schema do projeto e fuso horário do banco.
--
-- ATENÇÃO: recria o schema "reservas" do zero (DROP ... CASCADE).
-- Rodar só no banco de desenvolvimento.

SET client_min_messages = warning;

-- btree_gist permite usar o operador "=" de tipos escalares (sala_id)
-- dentro de um índice GiST. Sem ela, o EXCLUDE USING gist
-- (sala_id WITH =, periodo WITH &&) não pode ser criado.
CREATE EXTENSION IF NOT EXISTS btree_gist WITH SCHEMA public;

DROP SCHEMA IF EXISTS reservas CASCADE;
CREATE SCHEMA reservas;

-- O dia, a hora e o mês de uma reserva são calculados no horário de Brasília.
-- Os CHECKs, as views e as functions usam AT TIME ZONE 'America/Sao_Paulo'
-- explicitamente; aqui só ajustamos o padrão das sessões para exibir os
-- timestamptz no mesmo fuso.
DO $$
BEGIN
    EXECUTE format('ALTER DATABASE %I SET timezone TO %L',
                   current_database(), 'America/Sao_Paulo');
END
$$;

SET timezone = 'America/Sao_Paulo';
SET search_path = reservas, public;
