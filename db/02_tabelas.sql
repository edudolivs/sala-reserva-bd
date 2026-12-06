-- 02_tabelas.sql
-- Tabelas com PK, FK, UNIQUE, NOT NULL, CHECK e o EXCLUDE contra sobreposição.
--
-- Convenção de nomes das constraints: pk_, fk_, uq_, ck_, ex_ + tabela + regra.
-- criar_reserva usa esses nomes para traduzir violações em mensagens claras.

SET search_path = reservas, public;

CREATE TABLE usuario (
    id    integer      GENERATED ALWAYS AS IDENTITY,
    nome  text         NOT NULL,
    email email        NOT NULL,
    tipo  tipo_usuario NOT NULL,
    CONSTRAINT pk_usuario PRIMARY KEY (id),
    CONSTRAINT uq_usuario_email UNIQUE (email),
    CONSTRAINT ck_usuario_nome_nao_vazio CHECK (btrim(nome) <> '')
);

CREATE TABLE sala (
    id         integer   GENERATED ALWAYS AS IDENTITY,
    codigo     text      NOT NULL,
    nome       text      NOT NULL,
    tipo       tipo_sala NOT NULL,
    capacidade integer   NOT NULL,
    CONSTRAINT pk_sala PRIMARY KEY (id),
    CONSTRAINT uq_sala_codigo UNIQUE (codigo),
    CONSTRAINT ck_sala_capacidade_positiva CHECK (capacidade > 0)
);

CREATE TABLE recurso (
    id   integer GENERATED ALWAYS AS IDENTITY,
    nome text    NOT NULL,
    CONSTRAINT pk_recurso PRIMARY KEY (id),
    CONSTRAINT uq_recurso_nome UNIQUE (nome)
);

-- Associação N:N entre sala e recurso (ex.: LAB-01 tem 30 computadores).
-- ON DELETE CASCADE nas duas FKs: o vínculo não tem sentido sem a sala ou
-- sem o recurso, e não guarda histórico que valha preservar.
CREATE TABLE sala_recurso (
    sala_id    integer NOT NULL,
    recurso_id integer NOT NULL,
    quantidade integer NOT NULL DEFAULT 1,
    CONSTRAINT pk_sala_recurso PRIMARY KEY (sala_id, recurso_id),
    CONSTRAINT fk_sala_recurso_sala FOREIGN KEY (sala_id)
        REFERENCES sala (id) ON DELETE CASCADE,
    CONSTRAINT fk_sala_recurso_recurso FOREIGN KEY (recurso_id)
        REFERENCES recurso (id) ON DELETE CASCADE,
    CONSTRAINT ck_sala_recurso_quantidade_positiva CHECK (quantidade > 0)
);

-- periodo é um tstzrange com limites [inicio, fim): o fim é aberto, então
-- 08:00-10:00 e 10:00-12:00 NÃO se sobrepõem.
--
-- ON DELETE RESTRICT nas duas FKs: reservas são histórico (relatórios de
-- ocupação, auditoria). Não se apaga um usuário ou uma sala que já teve reserva.
CREATE TABLE reserva (
    id            bigint         GENERATED ALWAYS AS IDENTITY,
    usuario_id    integer        NOT NULL,
    sala_id       integer        NOT NULL,
    periodo       tstzrange      NOT NULL,
    participantes integer        NOT NULL,
    status        status_reserva NOT NULL DEFAULT 'ATIVA',
    criada_em     timestamptz    NOT NULL DEFAULT now(),
    CONSTRAINT pk_reserva PRIMARY KEY (id),
    CONSTRAINT fk_reserva_usuario FOREIGN KEY (usuario_id)
        REFERENCES usuario (id) ON DELETE RESTRICT,
    CONSTRAINT fk_reserva_sala FOREIGN KEY (sala_id)
        REFERENCES sala (id) ON DELETE RESTRICT,
    CONSTRAINT ck_reserva_participantes_positivo CHECK (participantes > 0),

    -- Intervalo limitado nas duas pontas, não vazio e no formato [inicio, fim).
    CONSTRAINT ck_reserva_periodo_valido CHECK (
        NOT isempty(periodo)
        AND NOT lower_inf(periodo) AND NOT upper_inf(periodo)
        AND lower_inc(periodo) AND NOT upper_inc(periodo)
    ),

    -- Duração máxima de 4 horas.
    CONSTRAINT ck_reserva_duracao_maxima CHECK (
        upper(periodo) - lower(periodo) <= interval '4 hours'
    ),

    -- Horário de funcionamento: 07:00 às 22:00 (Brasília), começo e fim no
    -- mesmo dia. taxa_ocupacao usa essas 15 h/dia como horas disponíveis.
    CONSTRAINT ck_reserva_horario_funcionamento CHECK (
        (lower(periodo) AT TIME ZONE 'America/Sao_Paulo')::time >= time '07:00'
        AND (upper(periodo) AT TIME ZONE 'America/Sao_Paulo')::time <= time '22:00'
        AND (lower(periodo) AT TIME ZONE 'America/Sao_Paulo')::date
          = (upper(periodo) AT TIME ZONE 'America/Sao_Paulo')::date
    ),

    -- Duas reservas ATIVAs da mesma sala não podem ter períodos que se
    -- sobreponham (&&). O WHERE faz reservas canceladas não bloquearem o
    -- horário. btree_gist é o que permite o "sala_id WITH =" num índice GiST.
    CONSTRAINT ex_reserva_sem_conflito
        EXCLUDE USING gist (sala_id WITH =, periodo WITH &&)
        WHERE (status = 'ATIVA')
);

-- Preenchida só pelo trigger de auditoria (03_triggers.sql).
--
-- reserva_id NÃO tem FK de propósito: o log precisa sobreviver à reserva, e o
-- trigger AFTER DELETE grava o id de uma linha que já não existe — uma FK
-- faria esse INSERT falhar.
CREATE TABLE log_reserva (
    id            bigint      GENERATED ALWAYS AS IDENTITY,
    reserva_id    bigint      NOT NULL,
    operacao      text        NOT NULL,
    dados_antigos jsonb,
    dados_novos   jsonb,
    usuario_db    text        NOT NULL DEFAULT session_user,
    registrado_em timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT pk_log_reserva PRIMARY KEY (id),
    CONSTRAINT ck_log_reserva_operacao CHECK (
        operacao IN ('INSERCAO', 'ALTERACAO', 'CANCELAMENTO', 'EXCLUSAO')
    )
);
