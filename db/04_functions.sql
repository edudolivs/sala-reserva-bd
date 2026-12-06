-- 04_functions.sql
-- Interface pública de escrita e cálculo: criar_reserva, cancelar_reserva,
-- taxa_ocupacao.
--
-- SECURITY DEFINER: a function roda com os privilégios do DONO (quem criou as
-- tabelas), então a role da aplicação consegue gravar em reserva sem ter
-- nenhum privilégio direto na tabela (os GRANTs ficam em 06_seguranca.sql).
-- SET search_path fixo: impede que quem chama "sequestre" nomes de tabelas
-- criando objetos homônimos em outro schema.
--
-- Os erros usam RAISE EXCEPTION com mensagens prontas para o usuário final;
-- a aplicação só repassa a mensagem.

SET search_path = reservas, public;

-- criar_reserva --------------------------------------------------------------
-- Valida e insere a reserva. A chamada de uma function é atômica: se qualquer
-- passo falhar, nada é gravado (nem a reserva, nem o log da auditoria).
-- Conflito de horário, duração, horário de funcionamento e limite de reservas
-- são garantidos pelas constraints e pelo trigger; aqui eles só ganham uma
-- mensagem mais clara.
CREATE FUNCTION criar_reserva(
    p_usuario_id    integer,
    p_sala_id       integer,
    p_inicio        timestamptz,
    p_fim           timestamptz,
    p_participantes integer
)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = reservas, pg_temp
AS $$
DECLARE
    v_sala       sala%ROWTYPE;
    v_reserva_id bigint;
    v_constraint text;
BEGIN
    IF p_usuario_id IS NULL OR p_sala_id IS NULL OR p_inicio IS NULL
       OR p_fim IS NULL OR p_participantes IS NULL THEN
        RAISE EXCEPTION 'Todos os campos da reserva são obrigatórios.'
            USING ERRCODE = 'null_value_not_allowed';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM usuario WHERE id = p_usuario_id) THEN
        RAISE EXCEPTION 'Usuário % não encontrado.', p_usuario_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    SELECT * INTO v_sala FROM sala WHERE id = p_sala_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Sala % não encontrada.', p_sala_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF p_fim <= p_inicio THEN
        RAISE EXCEPTION 'O fim da reserva (%) deve ser depois do início (%).',
                        to_char(p_fim AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
                        to_char(p_inicio AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI')
            USING ERRCODE = 'invalid_parameter_value';
    END IF;

    IF p_inicio <= now() THEN
        RAISE EXCEPTION 'Não é possível reservar no passado: o início deve ser depois de agora.'
            USING ERRCODE = 'invalid_parameter_value';
    END IF;

    -- A capacidade depende de duas tabelas (reserva e sala), por isso não
    -- cabe num CHECK de reserva.
    IF p_participantes > v_sala.capacidade THEN
        RAISE EXCEPTION 'A sala % comporta % pessoas; a reserva tem % participantes.',
                        v_sala.codigo, v_sala.capacidade, p_participantes
            USING ERRCODE = 'check_violation',
                  HINT = 'Escolha uma sala maior ou reduza o número de participantes.';
    END IF;

    BEGIN
        INSERT INTO reserva (usuario_id, sala_id, periodo, participantes)
        VALUES (p_usuario_id, p_sala_id, tstzrange(p_inicio, p_fim, '[)'), p_participantes)
        RETURNING id INTO v_reserva_id;
    EXCEPTION
        WHEN exclusion_violation THEN
            -- 23P01: o EXCLUDE ex_reserva_sem_conflito barrou a sobreposição.
            RAISE EXCEPTION 'A sala % já está reservada em parte do horário de % a %.',
                            v_sala.codigo,
                            to_char(p_inicio AT TIME ZONE 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI'),
                            to_char(p_fim AT TIME ZONE 'America/Sao_Paulo', 'HH24:MI')
                USING ERRCODE = 'exclusion_violation',
                      HINT = 'Consulte a agenda da sala e escolha outro horário.';
        WHEN check_violation THEN
            GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
            CASE v_constraint
                WHEN 'ck_reserva_duracao_maxima' THEN
                    RAISE EXCEPTION 'A reserva não pode durar mais de 4 horas.'
                        USING ERRCODE = 'check_violation';
                WHEN 'ck_reserva_horario_funcionamento' THEN
                    RAISE EXCEPTION 'A reserva deve ficar entre 07:00 e 22:00 do mesmo dia.'
                        USING ERRCODE = 'check_violation';
                ELSE
                    RAISE;  -- ex.: limite de reservas do trigger, já com mensagem clara
            END CASE;
    END;

    RETURN v_reserva_id;
END;
$$;


-- cancelar_reserva -----------------------------------------------------------
-- Cancelar é um UPDATE de status, nunca um DELETE: o trigger de auditoria
-- registra o CANCELAMENTO, e o EXCLUDE (WHERE status = 'ATIVA') libera o horário.
CREATE FUNCTION cancelar_reserva(
    p_reserva_id bigint,
    p_usuario_id integer
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = reservas, pg_temp
AS $$
DECLARE
    v_reserva reserva%ROWTYPE;
BEGIN
    -- FOR UPDATE: trava a reserva para que duas sessões não a cancelem ao
    -- mesmo tempo.
    SELECT * INTO v_reserva FROM reserva WHERE id = p_reserva_id FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Reserva % não encontrada.', p_reserva_id
            USING ERRCODE = 'no_data_found';
    END IF;

    IF v_reserva.usuario_id <> p_usuario_id THEN
        RAISE EXCEPTION 'A reserva % pertence a outro usuário.', p_reserva_id
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    IF v_reserva.status = 'CANCELADA' THEN
        RAISE EXCEPTION 'A reserva % já está cancelada.', p_reserva_id
            USING ERRCODE = 'invalid_parameter_value';
    END IF;

    IF lower(v_reserva.periodo) <= now() THEN
        RAISE EXCEPTION 'A reserva % já começou ou terminou e não pode ser cancelada.', p_reserva_id
            USING ERRCODE = 'invalid_parameter_value';
    END IF;

    UPDATE reserva SET status = 'CANCELADA' WHERE id = p_reserva_id;
END;
$$;


-- taxa_ocupacao --------------------------------------------------------------
-- Percentual do horário de funcionamento do mês em que a sala ficou reservada:
--   horas de reservas ATIVAs no mês / (dias do mês * 15 h) * 100
-- 15 h = 07:00 às 22:00, o mesmo horário imposto pelo
-- ck_reserva_horario_funcionamento. Como toda reserva começa e termina no
-- mesmo dia, cada uma pertence a um único mês.
CREATE FUNCTION taxa_ocupacao(
    p_sala_id integer,
    p_mes     date
)
RETURNS numeric(5,2)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = reservas, pg_temp
AS $$
DECLARE
    c_horas_por_dia CONSTANT numeric := 15;
    v_inicio_mes  date;
    v_dias_no_mes integer;
    v_horas       numeric;
BEGIN
    IF p_sala_id IS NULL OR p_mes IS NULL THEN
        RAISE EXCEPTION 'Informe a sala e o mês.'
            USING ERRCODE = 'null_value_not_allowed';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM sala WHERE id = p_sala_id) THEN
        RAISE EXCEPTION 'Sala % não encontrada.', p_sala_id
            USING ERRCODE = 'no_data_found';
    END IF;

    v_inicio_mes  := date_trunc('month', p_mes)::date;
    v_dias_no_mes := ((v_inicio_mes + interval '1 month')::date - v_inicio_mes);

    SELECT COALESCE(sum(extract(epoch FROM upper(periodo) - lower(periodo))) / 3600, 0)
      INTO v_horas
      FROM reserva
     WHERE sala_id = p_sala_id
       AND status = 'ATIVA'
       AND lower(periodo) >= (v_inicio_mes::timestamp AT TIME ZONE 'America/Sao_Paulo')
       AND lower(periodo) <  ((v_inicio_mes + interval '1 month')::timestamp AT TIME ZONE 'America/Sao_Paulo');

    RETURN round(100 * v_horas / (v_dias_no_mes * c_horas_por_dia), 2);
END;
$$;
