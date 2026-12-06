-- 05_views.sql
-- Interface pública de leitura: v_agenda_dia, v_reservas_usuario e a
-- materialized view mv_ocupacao_mensal.
--
-- Uma view comum roda com os privilégios do DONO da view, então a role da
-- aplicação pode ler a view (SELECT) sem ter acesso às tabelas por baixo.

SET search_path = reservas, public;

-- Agenda: reservas ATIVAs com o dia e as horas no horário de Brasília.
-- Uso: SELECT ... FROM v_agenda_dia WHERE sala_codigo = $1 AND dia = $2 ORDER BY hora_inicio;
CREATE VIEW v_agenda_dia AS
SELECT
    r.id                                                   AS reserva_id,
    s.id                                                   AS sala_id,
    s.codigo                                               AS sala_codigo,
    s.nome                                                 AS sala_nome,
    (lower(r.periodo) AT TIME ZONE 'America/Sao_Paulo')::date AS dia,
    (lower(r.periodo) AT TIME ZONE 'America/Sao_Paulo')::time AS hora_inicio,
    (upper(r.periodo) AT TIME ZONE 'America/Sao_Paulo')::time AS hora_fim,
    u.id                                                   AS usuario_id,
    u.nome                                                 AS usuario_nome,
    r.participantes
FROM reserva r
JOIN sala    s ON s.id = r.sala_id
JOIN usuario u ON u.id = r.usuario_id
WHERE r.status = 'ATIVA';


-- Todas as reservas de cada usuário, inclusive as canceladas, com a situação
-- calculada no momento da consulta.
CREATE VIEW v_reservas_usuario AS
SELECT
    u.id                                              AS usuario_id,
    u.nome                                            AS usuario_nome,
    u.email                                           AS usuario_email,
    r.id                                              AS reserva_id,
    s.codigo                                          AS sala_codigo,
    s.nome                                            AS sala_nome,
    lower(r.periodo) AT TIME ZONE 'America/Sao_Paulo' AS inicio,
    upper(r.periodo) AT TIME ZONE 'America/Sao_Paulo' AS fim,
    r.participantes,
    r.status,
    CASE
        WHEN r.status = 'CANCELADA'      THEN 'CANCELADA'
        WHEN lower(r.periodo) > now()    THEN 'FUTURA'
        WHEN upper(r.periodo) > now()    THEN 'EM ANDAMENTO'
        ELSE                                  'ENCERRADA'
    END                                               AS situacao,
    r.criada_em
FROM reserva r
JOIN usuario u ON u.id = r.usuario_id
JOIN sala    s ON s.id = r.sala_id;


-- Ocupação mensal por sala. É uma materialized view: o resultado fica gravado
-- e só muda com REFRESH (atualizar_ocupacao_mensal, abaixo). O relatório lê
-- um retrato rápido em vez de recalcular sobre as 10 mil+ reservas.
--
-- Produto cruzado salas x meses: uma sala sem reservas no mês aparece com 0%.
-- Os meses vão do primeiro ao último mês que tem alguma reserva ATIVA.
CREATE MATERIALIZED VIEW mv_ocupacao_mensal AS
WITH reservas_ativas AS (
    SELECT
        sala_id,
        date_trunc('month', lower(periodo) AT TIME ZONE 'America/Sao_Paulo')::date AS mes,
        extract(epoch FROM upper(periodo) - lower(periodo)) / 3600                 AS horas
    FROM reserva
    WHERE status = 'ATIVA'
),
meses AS (
    SELECT generate_series(min(mes), max(mes), interval '1 month')::date AS mes
    FROM reservas_ativas
),
totais AS (
    SELECT sala_id, mes, count(*) AS qtd_reservas, sum(horas) AS horas_reservadas
    FROM reservas_ativas
    GROUP BY sala_id, mes
)
SELECT
    s.id                                           AS sala_id,
    s.codigo                                       AS sala_codigo,
    s.nome                                         AS sala_nome,
    m.mes,
    COALESCE(t.qtd_reservas, 0)                    AS qtd_reservas,
    round(COALESCE(t.horas_reservadas, 0), 2)      AS horas_reservadas,
    taxa_ocupacao(s.id, m.mes)                     AS taxa_ocupacao_pct
FROM sala s
CROSS JOIN meses m
LEFT JOIN totais t ON t.sala_id = s.id AND t.mes = m.mes;

-- REFRESH ... CONCURRENTLY exige um índice único na materialized view. Com
-- ele, o relatório continua legível enquanto a MV é atualizada.
CREATE UNIQUE INDEX uq_mv_ocupacao_mensal_sala_mes
    ON mv_ocupacao_mensal (sala_id, mes);


-- Só o dono pode dar REFRESH numa materialized view; esta function deixa a
-- aplicação atualizar o relatório antes de exibi-lo.
CREATE FUNCTION atualizar_ocupacao_mensal()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = reservas, pg_temp
AS $$
BEGIN
    REFRESH MATERIALIZED VIEW CONCURRENTLY mv_ocupacao_mensal;
END;
$$;
