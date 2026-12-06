-- 03_triggers.sql
-- (a) Auditoria: grava em log_reserva toda inserção, alteração e cancelamento.
-- (b) Regra de negócio: um usuário tem no máximo 3 reservas ativas futuras.

SET search_path = reservas, public;

-- (a) AUDITORIA -------------------------------------------------------------
-- AFTER: só registra o que de fato foi gravado (se o INSERT/UPDATE falhar,
-- nada é logado). FOR EACH ROW: uma linha de log por reserva afetada.
CREATE FUNCTION fn_auditar_reserva()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    v_operacao text;
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_operacao := 'INSERCAO';
    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.status = 'ATIVA' AND NEW.status = 'CANCELADA' THEN
            v_operacao := 'CANCELAMENTO';
        ELSE
            v_operacao := 'ALTERACAO';
        END IF;
    ELSE  -- DELETE
        v_operacao := 'EXCLUSAO';
    END IF;

    -- session_user (e não current_user): dentro de uma function SECURITY
    -- DEFINER, current_user é o dono da function; session_user é quem conectou.
    INSERT INTO log_reserva (reserva_id, operacao, dados_antigos, dados_novos, usuario_db)
    VALUES (
        COALESCE(NEW.id, OLD.id),
        v_operacao,
        CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) END,
        CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) END,
        session_user
    );

    RETURN NULL;  -- o retorno de um trigger AFTER é ignorado
END;
$$;

CREATE TRIGGER trg_reserva_auditoria
    AFTER INSERT OR UPDATE OR DELETE ON reserva
    FOR EACH ROW
    EXECUTE FUNCTION fn_auditar_reserva();


-- (b) LIMITE DE RESERVAS ATIVAS FUTURAS -------------------------------------
-- BEFORE: valida antes de gravar e aborta com RAISE EXCEPTION.
-- Dispara no INSERT e nos UPDATEs que podem criar uma nova reserva ativa
-- futura (reativar, mudar o período ou trocar o usuário).
CREATE FUNCTION fn_limitar_reservas_ativas()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
    c_limite CONSTANT integer := 3;
    v_ativas_futuras  integer;
BEGIN
    -- Reservas passadas ou em andamento não contam para o limite.
    IF lower(NEW.periodo) <= now() THEN
        RETURN NEW;
    END IF;

    -- Concorrência: sem este lock, duas sessões do mesmo usuário poderiam
    -- contar 2 reservas ao mesmo tempo e ambas inserirem a 3ª e a 4ª.
    -- Travando a linha do usuário, a 2ª sessão espera a 1ª terminar; em
    -- READ COMMITTED, a contagem abaixo roda depois com um snapshot novo e
    -- já enxerga a reserva que a 1ª sessão gravou.
    PERFORM 1 FROM usuario WHERE id = NEW.usuario_id FOR UPDATE;

    SELECT count(*)
      INTO v_ativas_futuras
      FROM reserva
     WHERE usuario_id = NEW.usuario_id
       AND status = 'ATIVA'
       AND lower(periodo) > now()
       AND id <> NEW.id;  -- num UPDATE, não conta a própria reserva

    IF v_ativas_futuras >= c_limite THEN
        RAISE EXCEPTION 'Limite atingido: o usuário já tem % reservas ativas futuras (máximo %).',
                        v_ativas_futuras, c_limite
            USING ERRCODE = 'check_violation',
                  CONSTRAINT = 'trg_reserva_limite',
                  HINT = 'Cancele uma reserva futura antes de criar outra.';
    END IF;

    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_reserva_limite
    BEFORE INSERT OR UPDATE OF status, periodo, usuario_id ON reserva
    FOR EACH ROW
    WHEN (NEW.status = 'ATIVA')
    EXECUTE FUNCTION fn_limitar_reservas_ativas();
