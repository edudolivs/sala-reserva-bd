-- 01_tipos.sql
-- ENUMs e DOMAINs.

SET search_path = reservas, public;

-- Uma reserva nunca é apagada: cancelar muda o status para CANCELADA.
-- O EXCLUDE de reserva só considera as ATIVAs, então cancelar libera o horário.
CREATE TYPE status_reserva AS ENUM ('ATIVA', 'CANCELADA');

CREATE TYPE tipo_usuario AS ENUM ('ALUNO', 'PROFESSOR', 'FUNCIONARIO');

CREATE TYPE tipo_sala AS ENUM ('SALA', 'LABORATORIO');

-- DOMAIN: o CHECK de formato fica no tipo e vale em qualquer coluna que o use.
CREATE DOMAIN email AS text
    CONSTRAINT ck_email_formato
    CHECK (VALUE ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$');
