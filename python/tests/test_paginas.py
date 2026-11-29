"""Ordem das páginas de um capítulo enviado como imagens soltas.

Fixture: nomes e horas de download REAIS de um capítulo; o site de origem dá
nomes aleatórios (UUID) e a ordem certa é a do download.
"""
import io
import json
import time
import unittest
import zipfile

from test_tradutor import tm

# (nome, hora do download em ms), na ordem alfabética em que o seletor lista
BAIXADOS = [
    ("1b665222-3c10-4ced-8985-eb590df7f3e0.png", 1795914593000),
    ("39b41ce1-3347-4e4f-97c6-3f682b13a72d.png", 1795914559000),
    ("41fd4334-0037-45a9-9050-3ab383855bde.png", 1795914640000),
    ("45acd3a0-c285-484a-82ac-92ad8ce60078.png", 1795914613000),
    ("6c6c2373-de70-406c-8ce0-006e3e7e111f.png", 1795914632000),
    ("6d315323-80ab-4fe5-8f26-7f8e6e60f7d8.png", 1795914628000),
    ("764f2db8-2427-4f26-86d9-bd61f2a3b4c0.png", 1795914606000),
    ("8446ad05-272f-45da-a545-f4d86f646509.png", 1795914579000),
    ("8632853e-1e0d-43c3-9e14-6b13e572510a.png", 1795914636000),
    ("8cddce46-e85f-4fcd-b835-dfaf520897c5.png", 1795914617000),
    ("ab302198-2546-4dcd-8e6b-20e83a2c10da.png", 1795914569000),
    ("c4b07d12-8ad9-44f6-bd2b-e507221cec08.png", 1795914620000),
    ("df36f453-3410-4200-8627-7ab30dc885aa.png", 1795914610000),
]
ORDEM_CERTA = [
    "39b41ce1-3347-4e4f-97c6-3f682b13a72d.png",
    "ab302198-2546-4dcd-8e6b-20e83a2c10da.png",
    "8446ad05-272f-45da-a545-f4d86f646509.png",
    "1b665222-3c10-4ced-8985-eb590df7f3e0.png",
    "764f2db8-2427-4f26-86d9-bd61f2a3b4c0.png",
    "df36f453-3410-4200-8627-7ab30dc885aa.png",
    "45acd3a0-c285-484a-82ac-92ad8ce60078.png",
    "8cddce46-e85f-4fcd-b835-dfaf520897c5.png",
    "c4b07d12-8ad9-44f6-bd2b-e507221cec08.png",
    "6d315323-80ab-4fe5-8f26-7f8e6e60f7d8.png",
    "6c6c2373-de70-406c-8ce0-006e3e7e111f.png",
    "8632853e-1e0d-43c3-9e14-6b13e572510a.png",
    "41fd4334-0037-45a9-9050-3ab383855bde.png",
]


class TestOrdemPaginas(unittest.TestCase):
    def test_nome_aleatorio_nao_serve(self):
        self.assertFalse(tm.nomes_tem_ordem([n for n, _ in BAIXADOS]))
        self.assertTrue(tm.nomes_tem_ordem(["001.png", "002.png", "010.png"]))
        self.assertTrue(tm.nomes_tem_ordem(["image (1).jpg", "image (2).jpg"]))
        self.assertFalse(tm.nomes_tem_ordem(["capa.jpg", "fim.jpg"]))

    def test_regressao_automatica_usa_a_hora_do_download(self):
        arqs = [{"nome": n, "data": d, "selecao": i} for i, (n, d) in enumerate(BAIXADOS)]
        r, usado = tm.ordenar_paginas(arqs, "auto")
        self.assertEqual(usado, "data")
        self.assertEqual([a["nome"] for a in r], ORDEM_CERTA)

    def test_nome_numerado_vence_e_sem_dados_fica_a_selecao(self):
        arqs = [{"nome": "p 2.jpg", "data": 9, "selecao": 0}, {"nome": "p 10.jpg", "data": 1, "selecao": 1}]
        self.assertEqual([a["nome"] for a in tm.ordenar_paginas(arqs, "auto")[0]], ["p 2.jpg", "p 10.jpg"])
        sem = [{"nome": "b8f2c1d4e5f6a7b8.png", "data": None, "selecao": 1},
               {"nome": "a1c2e3f4a5b6c7d8.png", "data": None, "selecao": 0}]
        r, usado = tm.ordenar_paginas(sem, "auto")
        self.assertEqual((usado, r[0]["selecao"]), ("selecao", 0))

    def test_zip_com_nome_aleatorio_mantem_a_ordem_do_arquivo(self):
        png = io.BytesIO()
        tm.Image.new("RGB", (60, 60)).save(png, "PNG")
        buf = io.BytesIO()
        with zipfile.ZipFile(buf, "w") as z:
            for n in ORDEM_CERTA[:4]:
                z.writestr(n, png.getvalue())
        self.assertEqual([n for n, _ in tm.ler_zip(buf.getvalue())], ORDEM_CERTA[:4])


try:
    import flask
except ImportError:
    flask = None


@unittest.skipIf(flask is None, "Flask não instalado")
class TestSiteOrdemPaginas(unittest.TestCase):
    def test_regressao_upload_de_imagens_com_nome_aleatorio(self):
        import argparse
        import tempfile
        capt = {}
        flask.Flask.run = lambda self, **kw: capt.setdefault("app", self)
        tm.porta_livre = lambda p, h="": p
        tm.abrir_navegador = lambda u: True
        tm.Trabalhador.start = lambda self: None
        pasta = tempfile.mkdtemp()
        tm.cmd_web(argparse.Namespace(biblioteca=pasta, porta=5997, host="127.0.0.1", fonte=None,
                                      ocr="nuvem", chave="x", sfx=None))
        c = capt["app"].test_client()

        def png(w):
            b = io.BytesIO()
            tm.Image.new("RGB", (w, 60)).save(b, "PNG")
            return b.getvalue()
        # o navegador manda na ordem da seleção (aqui alfabética) + a hora de cada arquivo
        arquivos = [(io.BytesIO(png(60 + ORDEM_CERTA.index(n))), n) for n, _ in BAIXADOS]
        info = [{"n": n, "d": d, "i": i} for i, (n, d) in enumerate(BAIXADOS)]
        c.post("/traduzir", data={"de": "en", "nome": "Cap", "arquivos": arquivos,
                                   "arquivos_info": json.dumps(info)},
               content_type="multipart/form-data")
        bib = tm.Biblioteca(tm.Path(pasta))
        est = bib.estado("Cap")
        self.assertEqual(est["ordem_paginas"], "data")
        larguras = [tm.Image.open(bib.pasta / "Cap" / "orig" / f"{k}.img").width for k in sorted(est["paginas"])]
        self.assertEqual(larguras, [60 + i for i in range(len(ORDEM_CERTA))])
        self.assertIn('name="ordem_paginas"', c.get("/").get_data(as_text=True))


if __name__ == "__main__":
    unittest.main()
