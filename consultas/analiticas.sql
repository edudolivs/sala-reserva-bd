-- analiticas.sql
-- As 5 consultas analíticas do projeto. Juntas elas usam JOIN, GROUP BY/HAVING,
-- subconsulta, CTE e window functions (LAG e RANK).
--
-- Rodam como postgres (o "analista"), porque leem as tabelas diretamente; a
-- role app_reservas só enxerga as views.
--
--   docker compose exec db psql -U postgres -d reservas -f /consultas/analiticas.sql
--
-- Os resultados citados nos comentários são os da carga do 08_carga_10k.sql
-- (semente fixa, então se repetem em toda execução do run_all.sql).

SET search_path = reservas, public;


\echo '=== C1: salas com taxa de cancelamento acima de 10% ==='
-- Pergunta: quais salas têm mais de 10% das reservas canceladas?
-- Técnicas: JOIN, GROUP BY, HAVING.
--   * SUM(CASE WHEN ... THEN 1 ELSE 0 END) conta só as canceladas dentro do grupo.
--   * HAVING filtra GRUPOS (depois do GROUP BY); WHERE filtraria LINHAS antes.
--   * 100.0 (e não 100) evita a divisão inteira: 124 / 1157 em inteiros daria 0.
-- Resultado: 3 salas (LAB-04 com 10,7%, SALA-202 e SALA-103).
SELECT
    s.codigo                                                  AS sala,
    count(*)                                                  AS total_reservas,
    sum(CASE WHEN r.status = 'CANCELADA' THEN 1 ELSE 0 END)   AS canceladas,
    round(100.0 * sum(CASE WHEN r.status = 'CANCELADA' THEN 1 ELSE 0 END)
          / count(*), 1)                                      AS pct_canceladas
FROM reserva r
JOIN sala s ON s.id = r.sala_id
GROUP BY s.codigo
HAVING 100.0 * sum(CASE WHEN r.status = 'CANCELADA' THEN 1 ELSE 0 END) / count(*) > 10
ORDER BY pct_canceladas DESC;


\echo '=== C2: usuários que reservam mais que a média ==='
-- Pergunta: quem tem mais reservas ativas do que o usuário médio?
-- Técnicas: JOIN, GROUP BY, HAVING com SUBCONSULTA.
--   A subconsulta faz duas agregações em sequência:
--     1) a de dentro (tabela derivada "t") conta as reservas de CADA usuário;
--     2) a de fora tira a MÉDIA dessas contagens (~174 reservas por usuário).
--   Não dá para escrever avg(count(*)) direto: agregação dentro de agregação
--   não é permitida.
-- Resultado: lidera Carla Mendes (PROFESSOR) com 218 reservas.
SELECT
    u.nome,
    u.tipo,
    count(*) AS reservas_ativas
FROM reserva r
JOIN usuario u ON u.id = r.usuario_id
WHERE r.status = 'ATIVA'
GROUP BY u.id, u.nome, u.tipo
HAVING count(*) > (
    SELECT avg(qtd)
    FROM (
        SELECT count(*) AS qtd
        FROM reserva
        WHERE status = 'ATIVA'
        GROUP BY usuario_id
    ) AS t
)
ORDER BY reservas_ativas DESC;


\echo '=== C3: evolução mensal das reservas ==='
-- Pergunta: quantas reservas ativas houve por mês, e quanto variou em relação
-- ao mês anterior?
-- Técnicas: CTE (WITH) + window function LAG.
--   * A CTE "por_mes" é uma consulta com nome: calcula o total de cada mês e
--     deixa a consulta principal mais legível.
--   * LAG(qtd) OVER (ORDER BY mes) pega o valor da linha ANTERIOR na ordem dos
--     meses, sem juntar linhas (a window não reduz o número de linhas, ao
--     contrário do GROUP BY). No primeiro mês não há anterior: NULL.
-- Resultado: jan 962, fev 878 (-84), mar 993 (+115), ...
WITH por_mes AS (
    SELECT
        date_trunc('month', lower(periodo) AT TIME ZONE 'America/Sao_Paulo')::date AS mes,
        count(*) AS qtd
    FROM reserva
    WHERE status = 'ATIVA'
    GROUP BY 1
)
SELECT
    mes,
    qtd                                   AS reservas,
    LAG(qtd) OVER (ORDER BY mes)          AS mes_anterior,
    qtd - LAG(qtd) OVER (ORDER BY mes)    AS variacao
FROM por_mes
ORDER BY mes;


\echo '=== C4: top 3 salas por ocupação em cada mês ==='
-- Pergunta: em cada mês, quais as 3 salas mais ocupadas?
-- Técnicas: window function RANK com PARTITION BY + SUBCONSULTA no FROM.
--   * PARTITION BY mes reinicia o ranking a cada mês.
--   * RANK repete a posição em caso de empate e pula a seguinte (1, 2, 3, 3, 5).
--     ROW_NUMBER numeraria 1, 2, 3, 4 mesmo com empate. Exemplos reais:
--     em janeiro LAB-04 e SALA-202 empatam em 3º (aparecem 4 salas no mês);
--     em setembro SALA-102 e LAB-02 empatam em 1º e a próxima já é 3º.
--   * A subconsulta em volta é necessária porque window function não pode ser
--     usada no WHERE: primeiro calcula a posição, depois filtra pos <= 3.
--   * Lê a materialized view mv_ocupacao_mensal (rode atualizar_ocupacao_mensal()
--     antes se houver reservas novas).
SELECT mes, sala_codigo, taxa_ocupacao_pct, posicao
FROM (
    SELECT
        mes,
        sala_codigo,
        taxa_ocupacao_pct,
        RANK() OVER (PARTITION BY mes ORDER BY taxa_ocupacao_pct DESC) AS posicao
    FROM mv_ocupacao_mensal
) AS ranking
WHERE posicao <= 3
ORDER BY mes, posicao;


\echo '=== C5: uso de cada recurso ==='
-- Pergunta: quanto cada recurso foi usado, ou seja, quantas reservas e quantos
-- participantes passaram por salas que têm esse recurso?
-- Técnicas: JOIN de 4 tabelas passando pela tabela N:N sala_recurso, GROUP BY.
--   * count(DISTINCT sr.sala_id) conta salas sem repetir.
--   * A condição r.status = 'ATIVA' fica no ON do JOIN: só reservas ativas
--     entram na junção.
-- Resultado: Projetor lidera (7 salas, 7.359 reservas ativas).
SELECT
    rc.nome                        AS recurso,
    count(DISTINCT sr.sala_id)     AS salas_com_recurso,
    count(*)                       AS reservas,
    sum(r.participantes)           AS participantes
FROM recurso rc
JOIN sala_recurso sr ON sr.recurso_id = rc.id
JOIN reserva r       ON r.sala_id = sr.sala_id AND r.status = 'ATIVA'
GROUP BY rc.nome
ORDER BY reservas DESC;
