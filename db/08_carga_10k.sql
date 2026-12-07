-- 08_carga_10k.sql
-- Gera mais de 10 mil reservas com generate_series e random().
--
-- Como evitar conflito de horário (o EXCLUDE barraria): cada sala tem faixas
-- FIXAS de 2 horas por dia: 07-09, 09-11, 11-13, 13-15, 15-17, 17-19 e 19-21.
-- Dentro de uma sala essas faixas nunca se sobrepõem, então a carga não viola
-- o EXCLUDE. Todas ficam entre 07:00 e 22:00 e duram menos de 4 h, ou seja,
-- respeitam também os CHECKs de reserva.
--
-- Todas as reservas ficam NO PASSADO (jan a nov de 2026). Assim:
--   * o trigger de limite (3 reservas ativas futuras) não precisa ser
--     desligado: ele ignora reservas que não são futuras;
--   * nenhum usuário começa com reservas futuras, e qualquer um pode criar
--     reservas novas na demonstração.
-- O INSERT é direto na tabela (o script roda como dono), porque criar_reserva
-- não aceita reservas no passado.

SET search_path = reservas, public;

-- Semente fixa: random() passa a gerar sempre a mesma sequência, então toda
-- execução do run_all.sql produz exatamente os mesmos dados.
SELECT setseed(0.42);

-- 10 salas x 334 dias x 7 faixas = 23.380 faixas possíveis.
-- O WHERE random() < 0.5 ocupa mais ou menos metade delas (~11,7 mil).
INSERT INTO reserva (usuario_id, sala_id, periodo, participantes)
SELECT
    -- Usuário sorteado entre 1 e N. Funciona porque o banco é recriado do
    -- zero e os ids dos usuários vão de 1 a N, sem buracos.
    1 + floor(random() * (SELECT count(*) FROM usuario))::int,
    s.id,
    -- dia + hora vira um timestamp; AT TIME ZONE diz que é horário de Brasília.
    tstzrange(
        (d::date + h       * interval '1 hour') AT TIME ZONE 'America/Sao_Paulo',
        (d::date + (h + 2) * interval '1 hour') AT TIME ZONE 'America/Sao_Paulo',
        '[)'
    ),
    -- Entre 1 e a capacidade da sala (a capacidade é validada em
    -- criar_reserva, que a carga não usa; aqui respeitamos na mão).
    1 + floor(random() * s.capacidade)::int
FROM sala s
CROSS JOIN generate_series(date '2026-01-01', date '2026-11-30', interval '1 day') AS d
CROSS JOIN generate_series(7, 19, 2) AS h   -- hora de início: 7, 9, 11, ..., 19
WHERE random() < 0.5;

-- Cancela ~10% das reservas com o mesmo UPDATE que cancelar_reserva faz.
-- O trigger de auditoria registra cada uma como CANCELAMENTO em log_reserva.
UPDATE reserva SET status = 'CANCELADA' WHERE random() < 0.1;

-- Confere o requisito do enunciado: pelo menos 10 mil reservas.
DO $$
DECLARE
    v_total integer;
BEGIN
    SELECT count(*) INTO v_total FROM reserva;
    IF v_total < 10000 THEN
        RAISE EXCEPTION 'A carga gerou só % reservas; o mínimo é 10000.', v_total;
    END IF;
    RAISE NOTICE 'Carga concluída: % reservas.', v_total;
END
$$;

-- A materialized view foi criada vazia (no 05); agora ela é preenchida.
SELECT atualizar_ocupacao_mensal();

-- Atualiza as estatísticas que o planejador usa para escolher os planos.
ANALYZE reserva;
ANALYZE log_reserva;
