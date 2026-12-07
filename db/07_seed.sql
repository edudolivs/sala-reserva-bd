-- 07_seed.sql
-- Dados fixos para testes e para a demonstração: recursos, salas, os recursos
-- de cada sala e usuários. As reservas vêm depois, no 08_carga_10k.sql.

SET search_path = reservas, public;

INSERT INTO recurso (nome) VALUES
    ('Projetor'),
    ('Computador'),
    ('Quadro branco'),
    ('Ar-condicionado'),
    ('Lousa digital'),
    ('Caixa de som');

INSERT INTO sala (codigo, nome, tipo, capacidade) VALUES
    ('SALA-101', 'Sala 101',                     'SALA',        40),
    ('SALA-102', 'Sala 102',                     'SALA',        40),
    ('SALA-103', 'Sala 103',                     'SALA',        30),
    ('SALA-201', 'Sala 201',                     'SALA',        50),
    ('SALA-202', 'Sala 202',                     'SALA',        60),
    ('AUD-01',   'Miniauditório',                'SALA',        60),
    ('LAB-01',   'Laboratório de Programação 1', 'LABORATORIO', 30),
    ('LAB-02',   'Laboratório de Programação 2', 'LABORATORIO', 30),
    ('LAB-03',   'Laboratório de Redes',         'LABORATORIO', 20),
    ('LAB-04',   'Laboratório de Hardware',      'LABORATORIO', 20);

-- Recursos de cada sala. Em vez de escrever os ids (que são gerados pelo
-- banco), listamos código da sala e nome do recurso e buscamos os ids com JOIN.
INSERT INTO sala_recurso (sala_id, recurso_id, quantidade)
SELECT s.id, r.id, v.quantidade
FROM (VALUES
    ('SALA-101', 'Projetor',        1),
    ('SALA-101', 'Quadro branco',   1),
    ('SALA-101', 'Ar-condicionado', 2),
    ('SALA-102', 'Projetor',        1),
    ('SALA-102', 'Quadro branco',   1),
    ('SALA-103', 'Quadro branco',   1),
    ('SALA-201', 'Projetor',        1),
    ('SALA-201', 'Lousa digital',   1),
    ('SALA-201', 'Ar-condicionado', 2),
    ('SALA-202', 'Projetor',        1),
    ('SALA-202', 'Quadro branco',   2),
    ('AUD-01',   'Projetor',        2),
    ('AUD-01',   'Caixa de som',    4),
    ('AUD-01',   'Ar-condicionado', 3),
    ('LAB-01',   'Computador',      30),
    ('LAB-01',   'Projetor',        1),
    ('LAB-02',   'Computador',      30),
    ('LAB-02',   'Projetor',        1),
    ('LAB-03',   'Computador',      20),
    ('LAB-03',   'Quadro branco',   1),
    ('LAB-04',   'Computador',      20),
    ('LAB-04',   'Ar-condicionado', 1)
) AS v (sala_codigo, recurso_nome, quantidade)
JOIN sala    s ON s.codigo = v.sala_codigo
JOIN recurso r ON r.nome   = v.recurso_nome;

-- Usuários escritos à mão (bons para a demonstração)...
INSERT INTO usuario (nome, email, tipo) VALUES
    ('Ana Souza',        'ana.souza@universidade.edu.br',      'PROFESSOR'),
    ('Bruno Lima',       'bruno.lima@universidade.edu.br',     'PROFESSOR'),
    ('Carla Mendes',     'carla.mendes@universidade.edu.br',   'PROFESSOR'),
    ('Daniel Rocha',     'daniel.rocha@universidade.edu.br',   'PROFESSOR'),
    ('Elisa Martins',    'elisa.martins@universidade.edu.br',  'FUNCIONARIO'),
    ('Fábio Nunes',      'fabio.nunes@universidade.edu.br',    'FUNCIONARIO'),
    ('Gabriela Alves',   'gabriela.alves@universidade.edu.br', 'ALUNO'),
    ('Henrique Costa',   'henrique.costa@universidade.edu.br', 'ALUNO'),
    ('Isabela Freitas',  'isabela.freitas@universidade.edu.br','ALUNO'),
    ('João Pereira',     'joao.pereira@universidade.edu.br',   'ALUNO');

-- ...e mais 50 alunos gerados com generate_series: "Aluno 01" a "Aluno 50".
INSERT INTO usuario (nome, email, tipo)
SELECT 'Aluno ' || lpad(n::text, 2, '0'),
       'aluno' || lpad(n::text, 2, '0') || '@universidade.edu.br',
       'ALUNO'
FROM generate_series(1, 50) AS n;
