-- run_all.sql
-- Recria o banco do projeto a partir do zero, na ordem dos scripts.
-- Uso: psql -d reservas -f db/run_all.sql
-- \ir resolve os caminhos relativos a este arquivo, então pode ser chamado
-- de qualquer diretório.

\set ON_ERROR_STOP on

\ir 00_extensoes.sql
\ir 01_tipos.sql
\ir 02_tabelas.sql
\ir 03_triggers.sql
\ir 04_functions.sql
\ir 05_views.sql
\ir 06_seguranca.sql
\ir 07_seed.sql
\ir 08_carga_10k.sql
\ir 09_indices.sql
