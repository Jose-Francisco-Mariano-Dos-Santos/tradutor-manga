"""Testes do tradutor_manga.py (sem internet: OCR e tradução simulados).

    cd python && python3 -m unittest discover -s tests -v
"""
import importlib.util
import io
import os
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

os.environ.setdefault("TRADUTOR_MANGA_DADOS", tempfile.mkdtemp(prefix="tm_teste_"))
_ARQ = Path(__file__).resolve().parents[1] / "tradutor_manga.py"
_spec = importlib.util.spec_from_file_location("tradutor_manga", _ARQ)
tm = importlib.util.module_from_spec(_spec)
sys.modules["tradutor_manga"] = tm
_spec.loader.exec_module(tm)

np, Image, ImageDraw = tm.np, tm.Image, tm.ImageDraw
FONTE = next((str(p) for p in tm.FONTES_SISTEMA if p.exists()), None)


def pagina(W=800, H=3000):
    """Página sintética: quadros de retícula, balão, onomatopeia e caixa de narração."""
    arr = np.full((H, W, 3), 255, np.uint8)
    for y0 in range(0, H, 750):
        arr[y0 + 20:y0 + 720, 20:W - 20] = 235
        yy, xx = np.mgrid[y0 + 20:y0 + 720, 20:W - 20]
        arr[y0 + 20:y0 + 720, 20:W - 20][(yy % 6 < 2) & (xx % 6 < 2)] = 90
    img = Image.fromarray(arr)
    d = ImageDraw.Draw(img)
    f = tm._abrir_fonte(FONTE, 22) if FONTE else None
    fg = tm._abrir_fonte(FONTE, 60) if FONTE else None
    linhas = []
    for k, y0 in enumerate(range(0, H, 750)):
        bx, by = 80 + (k % 2) * 300, y0 + 80
        d.ellipse((bx, by, bx + 320, by + 200), fill=(255, 255, 255), outline=(0, 0, 0), width=3)
        for j, (t, desenho) in enumerate([("안녕하세요", "ANNYEONG"), ("반가워요 친구", "BANGAWO CHIN")]):
            tx, ty = bx + 90, by + 70 + j * 32
            d.text((tx, ty), desenho, font=f, fill=(0, 0, 0))
            w = int(d.textlength(desenho, font=f))
            linhas.append(tm.Linha(tx, ty + 2, tx + w, ty + 24, t, 0.9))
        sx, sy = 450 - (k % 2) * 300, y0 + 420
        d.text((sx, sy), "KWANG", font=fg, fill=(255, 255, 255), stroke_width=4, stroke_fill=(0, 0, 0))
        w = int(d.textlength("KWANG", font=fg))
        linhas.append(tm.Linha(sx, sy + 8, sx + w, sy + 62, "쾅", 0.9))
        cx, cy = 60, y0 + 620
        d.rectangle((cx - 10, cy - 10, cx + 380, cy + 50), fill=(250, 250, 250))
        d.text((cx, cy), "NARRATION BOX TEXT", font=f, fill=(0, 0, 0))
        w = int(d.textlength("NARRATION BOX TEXT", font=f))
        linhas.append(tm.Linha(cx, cy + 2, cx + w, cy + 24, "그날 이후로 모든 것이 변했다", 0.9))
    return img, linhas


class LeitorFalso:
    nome = "falso"
    falhou = False

    def __init__(self, linhas, junta=False):
        self.linhas, self.chamadas, self.junta_paginas = linhas, 0, junta

    def ler(self, img):
        self.chamadas += 1
        return list(self.linhas)

    def ler_paginas(self, imgs):
        self.chamadas += 1
        return [(list(self.linhas), True) for _ in imgs]

    def reler(self, img, g):
        return None


class TradutorFalso:
    destino = "pt"
    falhou = False
    TAB = {"안녕하세요 반가워요 친구": "Olá, prazer em te conhecer, meu amigo querido!",
           "그날 이후로 모든 것이 변했다": "Depois daquele dia, tudo mudou para sempre."}

    def traduzir(self, textos):
        return [self.TAB.get(t, "Tradução de teste") for t in textos]


def motor_falso(linhas, junta=False):
    m = tm.Motor.__new__(tm.Motor)
    m.origem, m.estilo, m.sfx, m.sfx_padrao = "ko", "auto", "auto", "auto"
    m.leitor = LeitorFalso(linhas, junta)
    m.tradutor = TradutorFalso()
    m.fonte = tm.Fonte(FONTE)
    m.diag = tm.Diagramador(m.fonte)
    m.cache_ocr = tm.CacheOCR()
    return m


class TestTexto(unittest.TestCase):
    def test_onomatopeias(self):
        S = tm.traduzir_sfx
        self.assertEqual(S("쾅!", "ko", "pt"), "BUM!")
        self.assertEqual(S("두근두근", "ko", "pt"), "TUM-TUM")
        self.assertEqual(S("ドーン", "ja", "pt"), "BUM")
        self.assertEqual(S("ゴゴゴゴ", "ja", "pt"), "")
        self.assertEqual(S("ㅋㅋㅋㅋ", "ko", "es"), "JAJAJA")
        self.assertEqual(S("哈哈哈", "zh", "pt"), "HAHAHA")
        self.assertEqual(S("BOOM!", "en", "pt"), "BUM!")
        self.assertEqual(S("엥?", "ko", "pt"), "HÃ?")
        self.assertIsNone(S("응?", "ko", "pt"))
        self.assertIsNone(S("안녕하세요", "ko", "pt"))

    def test_limpar_ocr(self):
        self.assertEqual(tm.limpar_ocr("안녕 l 하세요ㅋㅋㅋㅋㅋㅋ", "ko"), "안녕 하세요ㅋㅋㅋ")
        self.assertEqual(tm.limpar_ocr("| THINK SO", "en"), "I THINK SO")
        self.assertEqual(tm.limpar_ocr("10000원", "ko"), "10000원")

    def test_parece_frase(self):
        self.assertFalse(tm.parece_frase("쿵쿵쿵쿵쿵", "ko"))
        self.assertTrue(tm.parece_frase("여기는 출입 금지", "ko"))

    def test_altura_estimada_divide_caixa_de_varias_linhas(self):
        self.assertTrue(12 <= tm.Linha(178, 198, 345, 272, "안녕하세요 반가워요").corpo <= 22)

    def test_filtrar_ruido_recorta_caixa_fora_da_pagina(self):
        # REGRESSÃO v3.6: caixa fora da página derrubava a página inteira
        r = tm.filtrar_ruido([tm.Linha(10, 2900, 200, 3100, "안녕하세요"), tm.Linha(10, 5000, 90, 5050, "밖")],
                             "ko", 800, 3000)
        self.assertEqual(len(r), 1)
        self.assertEqual(r[0].y2, 3000)


class TestMascaras(unittest.TestCase):
    """As versões rápidas têm que dar o mesmo resultado da definição direta."""

    def test_estrutura_igual_a_definicao(self):
        rng = np.random.default_rng(1)
        for _ in range(100):
            h, w = rng.integers(20, 200, 2)
            tinta = rng.random((h, w)) < rng.uniform(0.2, 0.6)
            perto = np.zeros((h, w), bool)
            for _ in range(rng.integers(0, 5)):
                y, x = rng.integers(0, h), rng.integers(0, w)
                perto[y:y + rng.integers(3, 60), x:x + rng.integers(3, 80)] = True
            direto = tm.propagar(tinta, tinta & ~perto, max_iter=100000)
            self.assertTrue((tm.estrutura(tinta, perto) == direto).all())

    def test_dilatar_e_preencher(self):
        m = np.zeros((9, 9), bool)
        m[4, 4] = True
        self.assertEqual(tm.dilatar(m, 2).sum(), 13)
        anel = np.zeros((5, 5), bool)
        anel[1:4, 1:4] = True
        anel[2, 2] = False
        self.assertEqual(tm.preencher_buracos(anel).sum(), 9)


@unittest.skipIf(FONTE is None, "sem fonte TTF no sistema")
class TestPagina(unittest.TestCase):
    def test_pagina_sintetica(self):
        img, linhas = pagina()
        r = motor_falso(linhas).processar(img.copy())
        self.assertEqual(r.estado, "ok")
        self.assertGreaterEqual(r.baloes, 12)
        out, orig = np.array(r.imagem).astype(int), np.array(img).astype(int)
        # REGRESSÃO v3.6: retícula em volta da onomatopeia não pode ser pintada
        self.assertLess(np.abs(orig[390:420, 400:700] - out[390:420, 400:700]).mean(), 6)

    def test_limpeza_apaga_o_texto_original_do_balao(self):
        img, linhas = pagina()
        arr = np.array(img)
        grupos = tm.agrupar(arr, tm.filtrar_ruido(linhas, "ko", 800, 3000))
        baloes = [g for g in grupos if g.tipo == "balao"]
        self.assertEqual(len(baloes), 8)
        for g in baloes:
            tm.limpar_grupo(arr, g)
        x1, y1, x2, y2 = baloes[0].caixa
        self.assertLess((arr[y1:y2, x1:x2, 0] < 60).sum(), 20)

    def test_pre_leitura_reaproveita_imagem_e_cache(self):
        img, linhas = pagina(800, 1500)
        linhas = [l for l in linhas if l.y2 < 1500]
        m = motor_falso(linhas, junta=True)
        pags = [img, Image.fromarray(np.array(img)[:, ::-1].copy())]
        lidas = m.preler(pags)
        for im in lidas:
            m.processar(im)
        self.assertEqual(m.leitor.chamadas, 1)       # 1 pedido para 2 páginas
        self.assertTrue(all(getattr(im, "_tm_chave", None) for im in lidas))

    def test_leitor_local_nao_pre_le(self):
        m = motor_falso([])
        pags = [Image.new("RGB", (100, 100))] * 2
        self.assertEqual(m.preler(pags), pags)


class TestArquivos(unittest.TestCase):
    def test_ordem_das_partes_no_cbz(self):
        # REGRESSÃO v3.6: '001-2.jpg' saía antes de '001.jpg'
        nomes = ["001.jpg", "001-2.jpg", "002.jpg", "010.jpg", "001-10.jpg", "001-3.jpg"]
        self.assertEqual(sorted(nomes, key=tm.chave_arquivo_pagina),
                         ["001.jpg", "001-2.jpg", "001-3.jpg", "001-10.jpg", "002.jpg", "010.jpg"])

    def test_ler_zip_ignora_lixo_e_ordena(self):
        buf = io.BytesIO()
        png = io.BytesIO()
        Image.new("RGB", (60, 60)).save(png, "PNG")
        with zipfile.ZipFile(buf, "w") as z:
            for n in ("c/10.png", "c/2.png", "__MACOSX/c/._2.png", "c/leiame.txt"):
                z.writestr(n, png.getvalue())
        self.assertEqual([n for n, _ in tm.ler_zip(buf.getvalue())], ["2.png", "10.png"])

    def test_imagem_valida_so_pelo_cabecalho(self):
        b = io.BytesIO()
        Image.new("RGB", (80, 80)).save(b, "JPEG")
        self.assertTrue(tm.imagem_valida(b.getvalue()))
        self.assertFalse(tm.imagem_valida(b"lixo"))


class _Resposta:
    def __init__(self, status, corpo):
        self.status_code, self._corpo = status, corpo

    def json(self):
        return self._corpo

    def raise_for_status(self):
        if self.status_code >= 400:
            raise RuntimeError(f"HTTP {self.status_code}")


class _RequestsFalso:
    def __init__(self, status=200):
        self.status, self.pedidos = status, []

    def post(self, url, headers=None, json=None, timeout=None):
        self.pedidos.append((url, headers, json))
        return _Resposta(self.status, {"translations": [{"text": f"pt {t}"} for t in json["text"]]})


class TestDeepl(unittest.TestCase):
    def setUp(self):
        self._env = {k: os.environ.get(k) for k in ("TRADUTOR_MOTOR", "DEEPL_KEY")}
        os.environ["TRADUTOR_MOTOR"] = "deepl"
        os.environ["DEEPL_KEY"] = "abc:fx"

    def tearDown(self):
        for k, v in self._env.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    def test_deepl_primeiro_lote_e_idiomas(self):
        t = tm.Tradutor("ko", "pt")
        self.assertEqual(t.servicos[0][0], "deepl")
        t.requests = _RequestsFalso()
        self.assertEqual(t._deepl("안녕\n잘 가"), "pt 안녕\npt 잘 가")
        url, cab, corpo = t.requests.pedidos[0]
        self.assertEqual(url, "https://api-free.deepl.com/v2/translate")
        self.assertEqual(cab["Authorization"], "DeepL-Auth-Key abc:fx")
        self.assertEqual(corpo, {"text": ["안녕", "잘 가"], "source_lang": "KO", "target_lang": "PT-BR"})
        self.assertTrue(t._k("x").startswith("deepl|"))   # cache separado do gtx

    def test_cota_esgotada_vira_erro_legivel(self):
        t = tm.Tradutor("en", "pt")
        t.requests = _RequestsFalso(456)
        with self.assertRaisesRegex(RuntimeError, "cota do mês esgotada"):
            t._deepl("Hi")

    def test_sem_chave_usa_os_gratis(self):
        os.environ["DEEPL_KEY"] = ""
        t = tm.Tradutor("en", "pt")
        self.assertEqual([n for n, _ in t.servicos], ["gtx", "google", "mymemory"])
        self.assertFalse(t._k("x").startswith("deepl|"))


if __name__ == "__main__":
    unittest.main()


@unittest.skipIf(FONTE is None, "sem fonte TTF no sistema")
class TestEmenda(unittest.TestCase):
    """Balão cortado entre duas páginas (fase 9c): as metades vão juntas ao
    tradutor e cada página fica com a sua parte (mesmas regras do app)."""

    def test_repartir_e_parear(self):
        self.assertEqual(tm.repartir("olá tudo bem com você", "안녕", "하세요"), ("olá tudo", "bem com você"))
        self.assertEqual(tm.repartir("Sim", "네", "네"), ("Sim", "…"))
        self.assertEqual(tm.juntar_falas("それでは", "また", "ja"), "それではまた")
        a, b = ("안녕", True, 0.3, 0.5, None), ("하세요", False, 0.35, 0.55, None)
        self.assertEqual(tm.parear_bordas([a, ("x", True, 0.8, 0.9, None)], [b, ("y", False, 0, 0.1, None)]),
                         [(a, b)])

    def _paginas(self):
        f = tm.ImageFont.truetype(FONTE, 22)
        p1, p2 = Image.new("RGB", (600, 400), "white"), Image.new("RGB", (600, 400), "white")
        p1.putpixel((0, 0), (255, 0, 0))       # marca: o leitor falso sabe qual página é
        ImageDraw.Draw(p1).text((200, 362), "ANNYEONG", font=f, fill="black")
        ImageDraw.Draw(p2).text((210, 8), "HASEYO", font=f, fill="black")
        return p1, p2

    def _motor(self):
        class Leitor(LeitorFalso):
            def ler(self, img):
                self.chamadas += 1
                if tuple(img[0, 0]) == (255, 0, 0):
                    return [tm.Linha(200, 364, 330, 388, "안녕", 0.9)]
                return [tm.Linha(210, 10, 300, 34, "하세요", 0.9)]

        class Tradutor(TradutorFalso):
            def __init__(self):
                self.textos = []

            def traduzir(self, textos):
                self.textos += textos
                return ["olá tudo bem com você" if t == "안녕 하세요" else "sozinha" for t in textos]

        m = motor_falso([])
        m.leitor, m.tradutor = Leitor([]), Tradutor()
        return m

    def test_borda_achada_na_pagina(self):
        p1, _ = self._paginas()
        arr = np.array(p1)
        gs = tm.agrupar(arr, [tm.Linha(200, 364, 330, 388, "안녕", 0.9)])
        for g in gs:
            g.original = "안녕"
        b = tm.falas_na_borda(arr, gs)
        self.assertEqual([(x[0], x[1]) for x in b], [("안녕", True)])
        gs[0].original = "안녕."
        self.assertEqual(tm.falas_na_borda(arr, gs), [], "frase terminada não continua")

    def test_REGRESSAO_metades_traduzidas_juntas(self):
        p1, p2 = self._paginas()
        m = self._motor()
        r1 = m.processar(p1, p2)
        r2 = m.processar(p2)
        self.assertEqual((r1.estado, r2.estado), ("ok", "ok"))
        self.assertIn("안녕 하세요", m.tradutor.textos)
        self.assertNotIn("하세요", m.tradutor.textos, "a metade de baixo não vai sozinha")

    def test_sem_a_seguinte_traduz_sozinha(self):
        p1, p2 = self._paginas()
        m = self._motor()
        m.processar(p1)                        # sem a seguinte (última página / já pronta)
        m.processar(p2)
        self.assertEqual(m.tradutor.textos, ["안녕", "하세요"])
