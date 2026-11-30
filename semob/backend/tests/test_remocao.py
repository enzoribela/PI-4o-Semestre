"""Remoção de relatórios importados (DELETE /importacoes/{id}) e app.importador.remover."""
from datetime import date

import mongomock
import pytest
from fastapi.testclient import TestClient

from app.db import colecao_usuarios, obter_banco
from app.importador import importar, remover
from app.leitores import Relatorio
from app.main import app
from tests.conftest import cabecalho, inserir

# Compatibilidade mongomock x pymongo novo: o pymongo passa "sort" para o mongomock,
# que ainda não conhece esse argumento (quebra o bulk_write). Se o seu conftest.py já
# tiver um ajuste igual, pode apagar este.
from mongomock.collection import BulkOperationBuilder

_add_update_original = BulkOperationBuilder.add_update


def _add_update(self, *args, sort=None, **kwargs):
    return _add_update_original(self, *args, **kwargs)


BulkOperationBuilder.add_update = _add_update


# ---------------------------------------------------------------
# Relatórios montados na mão (sem passar pelo leitor de HTML)
# ---------------------------------------------------------------
def _resumo(dias, nome="Mensal_202608.html"):
    regs = [dict(data=date(2026, 8, d), dia_semana="Seg", veiculos=50, max_veiculos_faixa=47,
                 viagens_programadas=100, viagens_realizadas=99, km_produtivo=900.5,
                 km_improdutivo=40.0) for d in dias]
    return Relatorio(tipo="resumo_geral", nome_arquivo=nome, periodicidade="Mensal", gerado_em=None,
                     data_inicio=date(2026, 8, min(dias)), data_fim=date(2026, 8, max(dias)),
                     tabelas={"dias": regs})


def _passageiros(dias, total=1000, nome="Passageiros_Mensal.html"):
    regs = [dict(data=date(2026, 8, d), catraca=total // 2, antecipados=total // 4,
                 nao_pagantes=total // 4, total=total) for d in dias]
    return Relatorio(tipo="passageiros", nome_arquivo=nome, periodicidade="Mensal", gerado_em=None,
                     data_inicio=date(2026, 8, min(dias)), data_fim=date(2026, 8, max(dias)),
                     tabelas={"passageiros": regs})


def _linhas(valor_km, nome="Mensal_Linhas_202608.html"):
    regs = [dict(data=date(2026, 8, 1), linha="01", km_produtivo=valor_km, viagens=10),
            dict(data=date(2026, 8, 1), linha="02", km_produtivo=valor_km, viagens=12)]
    return Relatorio(tipo="linhas", nome_arquivo=nome, periodicidade="Mensal", gerado_em=None,
                     data_inicio=date(2026, 8, 1), data_fim=date(2026, 8, 1),
                     tabelas={"linhas_dia": regs})


def _id(resultado):
    from bson import ObjectId
    return ObjectId(resultado["id"])


@pytest.fixture
def banco():
    return mongomock.MongoClient().semob_teste


def _dia(banco, d):
    return banco.dias_operacao.find_one({"data": f"2026-08-{d:02d}"})


# ---------------------------------------------------------------
# Regras de negócio
# ---------------------------------------------------------------
def test_remover_passageiros_mantem_as_viagens_do_dia(banco):
    importar(banco, _resumo([1, 2]), b"resumo")
    r = importar(banco, _passageiros([1, 2]), b"pass")

    saida = remover(banco, _id(r))

    assert saida["removidos"] == {"dias_operacao.passageiros": 2}
    dia = _dia(banco, 1)
    assert dia["viagens"]["realizadas"] == 99
    assert "passageiros" not in dia or dia["passageiros"] == {}
    assert "passageiros" not in dia["origens"]
    assert banco.importacoes.count_documents({}) == 1  # só sobrou a do resumo


def test_remover_resumo_apaga_o_dia_que_ficou_sem_nada(banco):
    r = importar(banco, _resumo([1, 2]), b"resumo")
    importar(banco, _passageiros([2]), b"pass")  # o dia 2 ainda tem passageiros

    saida = remover(banco, _id(r))

    assert saida["removidos"] == {"dias_operacao.resumo": 2}
    assert _dia(banco, 1) is None  # ficou sem nenhuma parte: saiu
    dia2 = _dia(banco, 2)
    assert dia2 is not None and dia2["passageiros"]["total"] == 1000
    assert "resumo" not in dia2["origens"]  # sem origens.resumo o dia não aparece no dashboard


def test_dado_regravado_por_relatorio_mais_novo_nao_e_tocado(banco):
    antigo = importar(banco, _passageiros([1], total=1000), b"antigo", forcar=True)
    importar(banco, _passageiros([1], total=2000), b"novo")

    remover(banco, _id(antigo))

    assert _dia(banco, 1)["passageiros"]["total"] == 2000
    assert "passageiros" in _dia(banco, 1)["origens"]


def test_remover_lista_apaga_so_o_que_a_importacao_gravou(banco):
    r = importar(banco, _linhas(500.0), b"linhas")
    assert banco.linhas_dia.count_documents({}) == 2

    saida = remover(banco, _id(r))

    assert saida["removidos"] == {"linhas_dia": 2}
    assert banco.linhas_dia.count_documents({}) == 0


def test_lista_regravada_por_relatorio_mais_novo_continua(banco):
    antigo = importar(banco, _linhas(500.0), b"a")
    importar(banco, _linhas(700.0, nome="outro.html"), b"b")  # regrava as mesmas chaves

    remover(banco, _id(antigo))

    assert banco.linhas_dia.count_documents({}) == 2
    assert banco.linhas_dia.find_one({"linha": "01"})["kmProdutivo"] == 700.0


def test_remover_permite_enviar_o_mesmo_arquivo_de_novo(banco):
    rel = _passageiros([1])
    primeiro = importar(banco, rel, b"mesmo-arquivo")
    assert importar(banco, rel, b"mesmo-arquivo")["status"] == "duplicada"

    remover(banco, _id(primeiro))

    assert importar(banco, rel, b"mesmo-arquivo")["status"] == "concluida"


def test_reimportar_relatorio_substituido_e_removido(banco):
    antigo = importar(banco, _passageiros([1], total=1000), b"antigo")
    novo = importar(banco, _passageiros([1], total=2000), b"novo")
    remover(banco, _id(novo))

    resultado = importar(banco, _passageiros([1], total=1000), b"antigo")

    assert resultado["status"] == "concluida"
    assert resultado["id"] != antigo["id"]
    assert _dia(banco, 1)["passageiros"]["total"] == 1000
    assert importar(banco, _passageiros([1], total=1000), b"antigo")["status"] == "duplicada"


def test_reimportar_lista_substituida_restaura_registros(banco):
    importar(banco, _linhas(500.0), b"antigo")
    novo = importar(banco, _linhas(700.0), b"novo")
    remover(banco, _id(novo))

    resultado = importar(banco, _linhas(500.0), b"antigo")

    assert resultado["status"] == "concluida"
    assert banco.linhas_dia.count_documents({}) == 2
    assert banco.linhas_dia.find_one({"linha": "01"})["kmProdutivo"] == 500.0


def test_importacao_rejeitada_so_perde_o_registro(banco):
    rel = _resumo([1])
    rel.erros.append("arquivo com erro")
    r = importar(banco, rel, b"ruim")
    assert r["status"] == "rejeitada"

    saida = remover(banco, _id(r))

    assert saida["removidos"] == {}
    assert banco.importacoes.count_documents({}) == 0


def test_remover_importacao_inexistente_devolve_none(banco):
    from bson import ObjectId
    assert remover(banco, ObjectId()) is None


# ---------------------------------------------------------------
# Rota
# ---------------------------------------------------------------
@pytest.fixture
def api(banco):
    app.dependency_overrides[obter_banco] = lambda: banco
    app.dependency_overrides[colecao_usuarios] = lambda: banco.usuarios
    banco.usuarios.create_index("usuarioNormalizado", unique=True)
    yield TestClient(app)
    app.dependency_overrides.clear()


def test_admin_remove_pela_rota(api, banco):
    inserir(banco.usuarios, "admin", "admin123", "administrador")
    r = importar(banco, _passageiros([1]), b"x")
    h = cabecalho(api, "admin", "admin123")

    resp = api.delete(f"/importacoes/{r['id']}", headers=h)

    assert resp.status_code == 200
    assert resp.json()["removidos"] == {"dias_operacao.passageiros": 1}
    assert api.get("/importacoes", headers=h).json() == []


def test_funcionario_nao_remove(api, banco):
    inserir(banco.usuarios, "func", "123456", "funcionario")
    r = importar(banco, _passageiros([1]), b"x")
    h = cabecalho(api, "func", "123456")

    assert api.delete(f"/importacoes/{r['id']}", headers=h).status_code == 403
    assert banco.importacoes.count_documents({}) == 1
    assert _dia(banco, 1)["passageiros"]["total"] == 1000


def test_sem_login_nao_remove(api, banco):
    r = importar(banco, _passageiros([1]), b"x")
    assert api.delete(f"/importacoes/{r['id']}").status_code == 401


def test_id_invalido_ou_inexistente_devolve_404(api, banco):
    inserir(banco.usuarios, "admin", "admin123", "administrador")
    h = cabecalho(api, "admin", "admin123")
    assert api.delete("/importacoes/nao-e-um-id", headers=h).status_code == 404
    assert api.delete("/importacoes/507f1f77bcf86cd799439011", headers=h).status_code == 404
