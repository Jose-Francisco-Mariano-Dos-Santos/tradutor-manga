"""Ordem dos capítulos na biblioteca e no site."""
import os
import time
import unittest

from test_tradutor import tm  # carrega o módulo uma vez só


def caps(*itens):
    return [(nome, {"criado": criado, "origem": origem}) for nome, criado, origem in itens]


class TestNumeroCapitulo(unittest.TestCase):
    def test_extrai_obra_e_numero(self):
        self.assertEqual(tm.numero_capitulo("Solo Leveling 12"), ("solo leveling", 12.0))
        self.assertEqual(tm.numero_capitulo("solo_leveling_cap12.5.cbz"), ("solo leveling", 12.5))
        self.assertEqual(tm.numero_capitulo("Capítulo 3"), ("", 3.0))
        self.assertEqual(tm.numero_capitulo("Chapter 136"), ("", 136.0))
        self.assertIsNone(tm.numero_capitulo("Especial de natal"))


class TestOrdenar(unittest.TestCase):
    itens = caps(
        ("Cap 10", 300, "obra_010.cbz"),
        ("Cap 2", 100, "obra_002.cbz"),
        ("Extra", 50, "zzz.cbz"),
        ("Cap 1", 200, "obra_001.cbz"),
    )

    def test_automatica_pelo_numero(self):
        self.assertEqual(tm.ordenar_capitulos(self.itens, "auto"), ["Cap 1", "Cap 2", "Cap 10", "Extra"])

    def test_nome_do_arquivo(self):
        self.assertEqual(tm.ordenar_capitulos(self.itens, "nome"), ["Cap 1", "Cap 2", "Cap 10", "Extra"])
        sem_num = caps(("B", 1, "b.cbz"), ("A", 2, "a.cbz"))
        self.assertEqual(tm.ordenar_capitulos(sem_num, "nome"), ["A", "B"])

    def test_data_em_que_adicionei(self):
        self.assertEqual(tm.ordenar_capitulos(self.itens, "data"), ["Extra", "Cap 2", "Cap 1", "Cap 10"])

    def test_automatica_usa_o_arquivo_se_o_nome_nao_tem_numero(self):
        itens = caps(("Meu capítulo", 1, "obra 5.cbz"), ("Outro", 2, "obra 3.cbz"))
        self.assertEqual(tm.ordenar_capitulos(itens, "auto"), ["Outro", "Meu capítulo"])


class TestBiblioteca(unittest.TestCase):
    def test_regressao_capitulo_processado_por_ultimo_nao_sobe(self):
        """Antes: ordem pela modificação da pasta, que muda a cada página traduzida."""
        import tempfile
        from pathlib import Path
        bib = tm.Biblioteca(Path(tempfile.mkdtemp()))
        a = bib.novo("Cap 1", [("1.jpg", b"x")], {"origem": "c1.cbz"})
        time.sleep(0.01)
        b = bib.novo("Cap 2", [("1.jpg", b"x")], {"origem": "c2.cbz"})
        futuro = time.time() + 100              # o Cap 1 terminou de processar depois
        os.utime(bib.pasta / a, (futuro, futuro))
        self.assertEqual(bib.nomes("data"), [a, b])
        self.assertEqual(bib.nomes("auto"), [a, b])
        self.assertEqual(bib.ultimo_criado(), b)
        self.assertEqual(bib.estado(a)["origem"], "c1.cbz")

    def test_preferencia_salva(self):
        import tempfile
        from pathlib import Path
        bib = tm.Biblioteca(Path(tempfile.mkdtemp()))
        self.assertEqual(bib.preferencias(), {})
        bib.salvar_preferencias(ordem="nome")
        self.assertEqual(bib.preferencias()["ordem"], "nome")


try:
    import flask  # noqa: F401
except ImportError:
    flask = None


@unittest.skipIf(flask is None, "Flask não instalado")
class TestSite(unittest.TestCase):
    def test_seletor_de_ordem_e_leitor_seguem_a_escolha(self):
        import argparse
        import io
        import tempfile
        capt = {}
        flask.Flask.run = lambda self, **kw: capt.setdefault("app", self)
        tm.porta_livre = lambda p, h="": p
        tm.abrir_navegador = lambda u: True
        tm.Trabalhador.start = lambda self: None      # não processa: só a lista
        args = argparse.Namespace(biblioteca=tempfile.mkdtemp(), porta=5998, host="127.0.0.1", fonte=None,
                                  ocr="nuvem", chave="x", sfx=None)
        tm.cmd_web(args)
        c = capt["app"].test_client()
        png = io.BytesIO()
        tm.Image.new("RGB", (60, 60)).save(png, "PNG")
        for nome, arq in (("Obra 10", "obra_010.png"), ("Obra 2", "obra_002.png"), ("Obra 1", "obra_001.png")):
            c.post("/traduzir", data={"de": "en", "nome": nome, "arquivos": [(io.BytesIO(png.getvalue()), arq)]},
                   content_type="multipart/form-data")
            time.sleep(0.01)

        def ordem_na_pagina(html):
            return [n for _, n in sorted((html.index(f">📘 {n}<"), n) for n in ("Obra 1", "Obra 2", "Obra 10"))]
        self.assertEqual(ordem_na_pagina(c.get("/").get_data(as_text=True)), ["Obra 1", "Obra 2", "Obra 10"])
        html = c.get("/?ordem=data").get_data(as_text=True)
        self.assertEqual(ordem_na_pagina(html), ["Obra 10", "Obra 2", "Obra 1"])
        self.assertIn('value="data" selected', html)
        # a escolha fica salva e o leitor segue a mesma ordem
        self.assertIn('value="data" selected', c.get("/").get_data(as_text=True))
        leitor = c.get("/ler/Obra%202").get_data(as_text=True)
        self.assertIn("← Obra 10", leitor)
        self.assertIn("Obra 1 →", leitor)


if __name__ == "__main__":
    unittest.main()
