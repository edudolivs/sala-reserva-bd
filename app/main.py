"""Aplicação de reservas: só uma "casca" sobre o banco.

Toda regra (conflito de horário, limite de reservas, duração, capacidade)
está no PostgreSQL. Este programa só lê views, chama functions e mostra a
mensagem de erro que o banco devolver. Ele não valida nada: até um id
digitado errado vai para o banco, que recusa e explica o motivo.

Conecta como app_reservas, a role que só tem EXECUTE nas functions e
SELECT nas views (db/06_seguranca.sql).

Uso:  .venv/bin/python app/main.py
"""

import os

import psycopg

CONEXAO = os.environ.get(
    "DATABASE_URL",
    "host=localhost dbname=reservas user=app_reservas password=app_reservas",
)


def mostrar(cursor):
    """Imprime as linhas de um SELECT, com o nome das colunas no topo."""
    linhas = cursor.fetchall()
    if not linhas:
        print("(nenhum resultado)")
        return
    print(" | ".join(coluna.name for coluna in cursor.description))
    for linha in linhas:
        print(" | ".join(str(valor) for valor in linha))


def agenda(cur):
    sala = input("Id da sala: ")
    dia = input("Dia (AAAA-MM-DD): ")
    cur.execute(
        """SELECT hora_inicio, hora_fim, usuario_nome, participantes, reserva_id
             FROM v_agenda_dia
            WHERE sala_id = %s AND dia = %s::date
            ORDER BY hora_inicio""",
        (sala, dia),
    )
    mostrar(cur)


def criar(cur):
    usuario = input("Id do usuário: ")
    sala = input("Id da sala: ")
    dia = input("Dia (AAAA-MM-DD): ")
    inicio = input("Início (HH:MM): ")
    fim = input("Fim (HH:MM): ")
    participantes = input("Participantes: ")
    cur.execute(
        """SELECT criar_reserva(%s, %s,
                                (%s || ' ' || %s)::timestamptz,
                                (%s || ' ' || %s)::timestamptz,
                                %s)""",
        (usuario, sala, dia, inicio, dia, fim, participantes),
    )
    print(f"Reserva criada: id {cur.fetchone()[0]}")


def cancelar(cur):
    reserva = input("Id da reserva: ")
    usuario = input("Id do usuário: ")
    cur.execute("SELECT cancelar_reserva(%s, %s)", (reserva, usuario))
    print("Reserva cancelada.")


def relatorio(cur):
    mes = input("Mês (AAAA-MM): ")
    # Atualiza a materialized view antes de ler, para incluir reservas novas.
    cur.execute("SELECT atualizar_ocupacao_mensal()")
    cur.execute(
        """SELECT sala_codigo, qtd_reservas, horas_reservadas, taxa_ocupacao_pct
             FROM mv_ocupacao_mensal
            WHERE mes = (%s || '-01')::date
            ORDER BY taxa_ocupacao_pct DESC, sala_codigo""",
        (mes,),
    )
    mostrar(cur)


OPCOES = {
    "1": ("Agenda de uma sala no dia", agenda),
    "2": ("Criar reserva", criar),
    "3": ("Cancelar reserva", cancelar),
    "4": ("Relatório de ocupação do mês", relatorio),
}


def main():
    # autocommit: cada chamada é uma transação própria; se o banco recusar,
    # a conexão continua utilizável para a próxima opção.
    with psycopg.connect(CONEXAO, autocommit=True) as conexao:
        cur = conexao.cursor()
        while True:
            print()
            for numero, (titulo, _) in OPCOES.items():
                print(f"{numero}. {titulo}")
            print("0. Sair")
            escolha = input("> ").strip()
            if escolha == "0":
                break
            if escolha not in OPCOES:
                continue
            try:
                OPCOES[escolha][1](cur)
            except psycopg.Error as erro:
                # Só repassa a mensagem do RAISE EXCEPTION do banco.
                print(f"Erro: {erro.diag.message_primary}")
                if erro.diag.message_hint:
                    print(f"Dica: {erro.diag.message_hint}")


if __name__ == "__main__":
    main()
