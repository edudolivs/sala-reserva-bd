# Sistema de Reserva de Salas e Laboratórios

Trabalho de Banco de Dados: reserva de salas e laboratórios em que **toda a regra de negócio fica no PostgreSQL**, em constraints, triggers, functions, views e permissões. A aplicação em Python é só uma "casca": chama functions, lê views e repassa as mensagens de erro do banco. O enunciado está em [`projeto-bd.pdf`](projeto-bd.pdf).

## Integrantes

- Eduardo Oliveira
- Nicole Costa

## Pré-requisitos

- Docker (no Mac, via [colima](https://github.com/abiosoft/colima) ou Docker Desktop)
- Python 3.10 ou mais recente

## Como rodar

**1. Banco** (PostgreSQL 17 no Docker; recria tudo do zero, com a carga de 10 mil+ reservas):

```bash
docker compose up -d --wait
docker compose exec -T db psql -U postgres -d reservas -f /db/run_all.sql
```

**2. Aplicação** (conecta como `app_reservas`, que só executa functions e lê views):

```bash
python3 -m venv .venv
.venv/bin/pip install -r app/requirements.txt
.venv/bin/python app/main.py
```

**3. Consultas analíticas e EXPLAIN:**

```bash
docker compose exec -T db psql -U postgres -d reservas -f /consultas/analiticas.sql
docker compose exec -T db psql -U postgres -d reservas -f /consultas/explain.sql
```

**4. Demonstração de concorrência:** dois terminais, seguindo [`demo/roteiro.md`](demo/roteiro.md).

## Onde está cada requisito do enunciado

| Requisito | Arquivo |
|---|---|
| 2. Aplicação com os 4 comandos | [`app/main.py`](app/main.py) |
| 3.1 DER conceitual e lógico, 3FN | [`docs/normalizacao.md`](docs/normalizacao.md), [`docs/der_conceitual.png`](docs/der_conceitual.png), [`docs/der_logico.png`](docs/der_logico.png) |
| 3.2 Tipos (ENUM, DOMAIN) | [`db/01_tipos.sql`](db/01_tipos.sql) |
| 3.2 Tabelas, PK, FK, CHECK, EXCLUDE USING gist | [`db/02_tabelas.sql`](db/02_tabelas.sql) |
| 3.3 Triggers de auditoria e de limite | [`db/03_triggers.sql`](db/03_triggers.sql) |
| 3.3 `criar_reserva`, `cancelar_reserva`, `taxa_ocupacao` | [`db/04_functions.sql`](db/04_functions.sql) |
| 3.4 Views e materialized view | [`db/05_views.sql`](db/05_views.sql) |
| 3.4 5 consultas analíticas | [`consultas/analiticas.sql`](consultas/analiticas.sql) |
| 3.4 10 mil+ reservas | [`db/07_seed.sql`](db/07_seed.sql), [`db/08_carga_10k.sql`](db/08_carga_10k.sql) |
| 3.4 2 índices + EXPLAIN ANALYZE | [`db/09_indices.sql`](db/09_indices.sql), [`docs/explain.md`](docs/explain.md) |
| 3.5 Duas sessões simultâneas | [`demo/`](demo/) |
| 3.5 Role `app_reservas` | [`db/06_seguranca.sql`](db/06_seguranca.sql) |
