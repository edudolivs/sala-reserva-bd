# Demonstração de concorrência: duas sessões, mesmo horário

**Objetivo (enunciado 3.5):** mostrar que dois usuários, em sessões simultâneas, não conseguem reservar a mesma sala em horários que se sobrepõem.

**Quem garante a regra:** o banco, pela constraint `ex_reserva_sem_conflito` da tabela `reserva` (`db/02_tabelas.sql`):

```sql
EXCLUDE USING gist (sala_id WITH =, periodo WITH &&) WHERE (status = 'ATIVA')
```

A aplicação não confere nada. As duas sessões usam a role `app_reservas`, como a aplicação faria, e só chamam `criar_reserva`.

## Cenário

| Sessão | Usuário | Sala | Horário em 15/03/2027 |
|---|---|---|---|
| A | 1 (Ana Souza) | 7 (LAB-01) | 08:00–10:00 |
| B | 2 (Bruno Lima) | 7 (LAB-01) | 09:00–11:00 (sobrepõe 09:00–10:00) |

Os ids valem para um banco recém-criado pelo `run_all.sql`.

## Passo a passo

1. **Preparar** o banco limpo (qualquer terminal):
   ```bash
   docker compose up -d --wait
   docker compose exec -T db psql -U postgres -d reservas -f /db/run_all.sql
   ```
2. **Terminal 1, sessão A:**
   ```bash
   docker compose exec db psql -U app_reservas -d reservas -f /demo/sessao_a.sql
   ```
   A reserva é criada (o id aparece na tela), mas a transação **continua aberta**: o script para no `\prompt` e espera um Enter.
3. **Terminal 2, sessão B:**
   ```bash
   docker compose exec db psql -U app_reservas -d reservas -f /demo/sessao_b.sql
   ```
   A sessão B **fica travada**, sem resposta.
4. *(Opcional)* **Terminal 3** mostra que B está esperando um lock:
   ```bash
   docker compose exec db psql -U postgres -d reservas -c "SELECT pid, usename, state, wait_event_type, wait_event, left(query, 45) AS query FROM pg_stat_activity WHERE datname = 'reservas' AND usename = 'app_reservas';"
   ```
5. **Terminal 1:** tecle **Enter**. A sessão A dá COMMIT.
6. **Terminal 2:** na mesma hora, a sessão B recebe o erro:
   `A sala LAB-01 já está reservada em parte do horário de 15/03/2027 09:00 a 11:00.`
7. **Conferir** a agenda: só a reserva da sessão A existe.
   ```bash
   docker compose exec db psql -U postgres -d reservas -c "SELECT reserva_id, hora_inicio, hora_fim, usuario_nome FROM reservas.v_agenda_dia WHERE sala_codigo = 'LAB-01' AND dia = '2027-03-15';"
   ```
8. **Variante (ROLLBACK):** recrie o banco (passo 1). No terminal 1, abra o psql interativo (`docker compose exec db psql -U app_reservas -d reservas`) e digite à mão as duas primeiras linhas da sessão A:
   ```sql
   BEGIN;
   SELECT criar_reserva(1, 7, '2027-03-15 08:00-03', '2027-03-15 10:00-03', 10);
   ```
   Rode a sessão B no terminal 2 (passo 3); ela trava. Volte ao terminal 1 e digite `ROLLBACK;`. A sessão B então **consegue** reservar.

## Por que acontece assim (explicação para a prova oral)

- Ao inserir, o Postgres procura no índice GiST do EXCLUDE uma reserva ATIVA da mesma sala com período sobreposto (`&&`).
- A sessão B encontra a linha da sessão A, que **ainda não foi confirmada**. O Postgres não sabe se A vai dar COMMIT ou ROLLBACK, então **B espera** a transação de A terminar. Por isso o `wait_event` é `transactionid`.
- **Se A confirma (COMMIT)**, a linha passa a existir de verdade e o EXCLUDE barra B com o erro `23P01` (exclusion_violation). O `criar_reserva` captura esse erro e o troca pela mensagem em português.
- **Se A desfaz (ROLLBACK)**, a linha nunca existiu, e B grava normalmente.
- **Por que a aplicação não pode fazer essa checagem:** se ela fizesse um `SELECT` para ver se o horário está livre e depois um `INSERT`, as duas sessões poderiam ler "livre" ao mesmo tempo e ambas inserir. É uma condição de corrida. A constraint resolve isso no próprio momento da gravação, dentro do banco.

## Resultado obtido (06/12/2026, Postgres 17 no Docker)

**Cenário 1: A dá COMMIT, B falha.** Rodei os arquivos `sessao_a.sql` e `sessao_b.sql`. O Enter da sessão A veio cerca de 4 s depois, e B começou 1 s depois de A.

Terminal 1 (sessão A):
```
Sessão A: criando reserva no LAB-01, 08:00-10:00 (ainda SEM COMMIT)
BEGIN
 reserva_criada
----------------
          11577
(1 row)

Agora rode a sessao B no outro terminal. Quando ela travar, tecle Enter aqui para dar COMMIT.
COMMIT
Sessão A: COMMIT feito. Veja o outro terminal.
```

Terminal 2 (sessão B). Ficou parada cerca de 3 s (`real 2,98`) até o COMMIT de A:
```
Sessão B: tentando reservar o LAB-01, 09:00-11:00... (vai esperar a sessão A)
BEGIN
psql:/demo/sessao_b.sql:8: ERROR:  A sala LAB-01 já está reservada em parte do horário de 15/03/2027 09:00 a 11:00.
HINT:  Consulte a agenda da sala e escolha outro horário.
ROLLBACK
Sessão B: fim.
```

Terminal 3, enquanto B esperava. A sessão B (pid 253) aparece esperando a transação de A:
```
 pid |   usename    | state  | wait_event_type |  wait_event   |                     query
-----+--------------+--------+-----------------+---------------+-----------------------------------------------
 247 | app_reservas | active | Timeout         | PgSleep       | SELECT pg_sleep(6);
 253 | app_reservas | active | Lock            | transactionid | SELECT criar_reserva(2,7,'2027-03-15 09:00-03
```
(Nesse teste automatizado, a sessão A segurava a transação com `pg_sleep(6)` em vez do `\prompt`.)

Agenda depois do cenário 1: só a reserva de A.
```
 reserva_id | hora_inicio | hora_fim | usuario_nome
------------+-------------+----------+--------------
      11577 | 08:00:00    | 10:00:00 | Ana Souza
```

**Cenário 2: A dá ROLLBACK, B consegue.** B também esperou cerca de 4 s e, depois do ROLLBACK de A, gravou a reserva:
```
 reserva_b
-----------
     11578
```
Agenda depois do cenário 2: só a reserva de B.
```
 reserva_id | hora_inicio | hora_fim | usuario_nome
------------+-------------+----------+--------------
      11578 | 09:00:00    | 11:00:00 | Bruno Lima
```
