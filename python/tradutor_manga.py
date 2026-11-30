#!/usr/bin/env python3
"""
Tradutor automático de mangá / manhwa / manhua  — v3.6
======================================================

Lê o texto das páginas (OCR), descobre a forma de cada balão, apaga o texto
original, traduz e encaixa a tradução seguindo o contorno do balão.

Idiomas de origem: coreano (ko), japonês (ja), chinês simplificado (zh),
chinês tradicional (zh-tw) e inglês (en). Destino padrão: português (pt).

USO
---
  Celular (Android + Termux), sem PC. Serve o Termux da Play Store ou do F-Droid:
       pkg install python
       python tradutor_manga.py preparar                       # 1ª vez: instala o resto
       python tradutor_manga.py chave SUA_CHAVE_DO_OCR_SPACE   # 1ª vez
       python tradutor_manga.py web
     O navegador abre sozinho em http://127.0.0.1:5000 (se não abrir, digite).
     (No Termux o servidor só aceita o próprio celular. Para abrir de outro
      aparelho na mesma rede: python tradutor_manga.py web --host 0.0.0.0)

  iPhone/iPad (não existe Termux no iOS; use um destes, grátis na App Store):
     a-Shell:  pip já vem; numpy e Pillow também.
               python tradutor_manga.py preparar   e depois   python tradutor_manga.py web
     iSH:      apk add python3   e depois os mesmos comandos (o preparar usa o apk)
     No iOS a leitura é pela nuvem (OCR.space); deixe o app aberto enquanto traduz.

  Leitura de texto LOCAL (EasyOCR, sem limite de pedidos) — PC ou Termux:
       python tradutor_manga.py instalar-ocr
     Depois disso ele é usado sozinho; se falhar, volta para a nuvem.
     (no PC: pip install manga-ocr  melhora muito o japonês)

  PC:
       python tradutor_manga.py preparar      (ou: pip install deep-translator pillow numpy flask requests)
       python tradutor_manga.py web            (e abra pelo celular no Wi-Fi)
       python tradutor_manga.py traduzir CAPITULO.cbz --de ko --cbz

  Opções úteis:  --ocr local|nuvem   --estilo auto|maiusculas|normal
                 --sfx auto|traduzir|manter  (onomatopeias; ou TRADUTOR_SFX=...)
                 --tradutor deepl  (DeepL primeiro; chave em DEEPL_KEY=...; ou
                   TRADUTOR_MOTOR=deepl). Sem cota/internet cai nos grátis.
                   auto: dicionário de onomatopeias; texto na arte que for frase é
                   traduzido; onomatopeia desconhecida fica original (sem apagar a arte)
                 --fonte arquivo.ttf (qualquer fonte de quadrinho com acentos;
                 ou coloque .ttf/.otf em ~/.tradutor_manga/fontes)

  Repescagem (ligada por padrão): depois da 1ª leitura, os trechos com
  cara de texto que ficaram sem leitura (ou com leitura ruim) são recortados,
  realçados (texto preto no branco) e ampliados, e lidos de novo.
  Variáveis: TRADUTOR_REPESCAGEM=0 desliga; TRADUTOR_REPESCAGEM_PROPORCAO
  (padrão 1.0) = teto de pedidos extras em relação à 1ª leitura (nuvem).

  No leitor: progresso ao vivo, tentar de novo páginas com falha, baixar
  .cbz, apagar capítulo e ir para o capítulo anterior/próximo.
"""

from __future__ import annotations

import argparse
import atexit
import hashlib
import io
import json
import os
import queue
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
import unicodedata
import zipfile
from dataclasses import dataclass
from pathlib import Path

try:                      # numpy e Pillow: se faltarem, o "preparar" instala
    import numpy as np
    from PIL import Image, ImageDraw, ImageFont, ImageOps
    _FALTA_BASE = None
except ImportError as _erro_base:
    np = Image = ImageDraw = ImageFont = ImageOps = None
    _FALTA_BASE = _erro_base

try:                      # OpenCV é opcional (no celular roda sem)
    import cv2
except Exception:         # ImportError ou .so quebrado (OSError) no Termux
    cv2 = None

if os.environ.get("TRADUTOR_SO_NUMPY") == "1":
    cv2 = None            # testes/diagnóstico: força o caminho sem bibliotecas em C

ndi = None
if cv2 is None and os.environ.get("TRADUTOR_SO_NUMPY") != "1":
    try:                  # SciPy (vem com o EasyOCR no Termux): rotulagem em C
        from scipy import ndimage as ndi
    except Exception:
        ndi = None

if Image is not None:
    Image.MAX_IMAGE_PIXELS = 300_000_000     # webtoons são enormes; não é bomba

VERSAO = "3.6"
PASTA_DADOS = Path(os.environ.get("TRADUTOR_MANGA_DADOS",
                                  Path.home() / ".tradutor_manga"))
ARQUIVO_CHAVE = Path.home() / ".tradutor_manga_chave"


for _fluxo in (sys.stdout, sys.stderr):      # console do Windows: sem quebrar com ✓ ⚠
    try:
        _fluxo.reconfigure(errors="replace")
    except Exception:
        pass


def log(msg: str):
    try:
        print(msg, flush=True)
    except UnicodeEncodeError:
        print(msg.encode("ascii", "replace").decode("ascii"), flush=True)


def substituir(tmp: Path, destino: Path, tentativas: int = 40):
    """Troca o arquivo de uma vez. No Windows a troca falha se outro
    programa (o navegador, o leitor) estiver com o arquivo aberto naquele
    instante: tenta de novo por alguns segundos."""
    for i in range(tentativas):
        try:
            tmp.replace(destino)
            return
        except PermissionError:
            if i == tentativas - 1:
                raise
            time.sleep(0.1)


def salvar_json(caminho: Path, dados):
    """Grava JSON de forma atômica (não corrompe se o app for fechado)."""
    caminho.parent.mkdir(parents=True, exist_ok=True)
    tmp = caminho.with_name(caminho.name + ".tmp")
    tmp.write_text(json.dumps(dados, ensure_ascii=False), encoding="utf-8")
    substituir(tmp, caminho)


def ler_json(caminho: Path, padrao):
    for i in range(20):
        try:
            return json.loads(caminho.read_text(encoding="utf-8"))
        except PermissionError:          # Windows: arquivo sendo trocado agora
            time.sleep(0.05)
        except (OSError, ValueError):
            return padrao
    return padrao


# ==========================================================================
# Idiomas
# ==========================================================================

# código -> (códigos do EasyOCR, código dos tradutores, letras esperadas, junta)
IDIOMAS = {
    "ko":    (["ko", "en"],     "ko",    "\uac00-\ud7af\u1100-\u11ff\u3130-\u318f", " "),
    "ja":    (["ja", "en"],     "ja",    "\u3040-\u30ff\u31f0-\u31ff\u4e00-\u9fff\u3400-\u4dbf\uff66-\uff9f", ""),
    "zh":    (["ch_sim", "en"], "zh-CN", "\u4e00-\u9fff\u3400-\u4dbf", ""),
    "zh-tw": (["ch_tra", "en"], "zh-TW", "\u4e00-\u9fff\u3400-\u4dbf", ""),
    "en":    (["en"],           "en",    "", " "),
}
NOMES_IDIOMAS = {
    "ko": "Coreano (manhwa)", "ja": "Japonês (mangá)",
    "zh": "Chinês simplificado (manhua)", "zh-tw": "Chinês tradicional",
    "en": "Inglês",
}
LATINO = "A-Za-z\u00c0-\u024f"
EXTENSOES_IMG = {".png", ".jpg", ".jpeg", ".jfif", ".webp", ".bmp", ".gif", ".avif"}


# ==========================================================================
# Chave do OCR.space
# ==========================================================================

def ler_chave_salva() -> str | None:
    try:
        return ARQUIVO_CHAVE.read_text().strip() or None
    except OSError:
        return None


def salvar_chave(chave: str):
    ARQUIVO_CHAVE.write_text(chave.strip())
    try:
        ARQUIVO_CHAVE.chmod(0o600)
    except OSError:
        pass


# ==========================================================================
# Fontes
# ==========================================================================

FONTES_QUADRINHO = [   # fontes de quadrinho livres (SIL OFL), com acentos
    ("ComicNeue-Bold.ttf", [
        "https://raw.githubusercontent.com/google/fonts/main/ofl/comicneue/ComicNeue-Bold.ttf",
        "https://github.com/google/fonts/raw/main/ofl/comicneue/ComicNeue-Bold.ttf"]),
    ("ComicRelief-Bold.ttf", [
        "https://raw.githubusercontent.com/google/fonts/main/ofl/comicrelief/ComicRelief-Bold.ttf",
        "https://github.com/google/fonts/raw/main/ofl/comicrelief/ComicRelief-Bold.ttf"]),
]

FONTES_SISTEMA = [
    Path("C:/Windows/Fonts/comicbd.ttf"),
    Path("/system/fonts/Roboto-Bold.ttf"),            # Android
    Path("/system/fonts/DroidSans-Bold.ttf"),
    Path("/system/fonts/Roboto-Regular.ttf"),
    Path("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"),
    Path("/usr/share/fonts/TTF/DejaVuSans-Bold.ttf"),
    Path("/Library/Fonts/Arial Bold.ttf"),
    Path("C:/Windows/Fonts/arialbd.ttf"),
]


def _abrir_fonte(caminho, tam: int, dados: bytes | None = None):
    """Abre a fonte pelos BYTES do arquivo: no Windows, a biblioteca de
    fontes não abre caminhos com acento (ex.: C:\\Users\\José\\...)."""
    if dados is None:
        dados = Path(caminho).read_bytes()
    return ImageFont.truetype(io.BytesIO(dados), tam)


def _fonte_valida(caminho: Path) -> bool:
    try:
        f = _abrir_fonte(caminho, 20)
        return f.getlength("Ação é") > 0
    except Exception:
        return False


def baixar_fonte_quadrinho() -> Path | None:
    pasta = PASTA_DADOS / "fontes"
    for nome, _ in FONTES_QUADRINHO:
        if (pasta / nome).exists() and _fonte_valida(pasta / nome):
            return pasta / nome
    marca = pasta / ".tentou_baixar"
    if marca.exists() and time.time() - marca.stat().st_mtime < 86400:
        return None                  # sem internet ontem: não trava toda vez
    try:
        import requests
    except ImportError:
        return None
    pasta.mkdir(parents=True, exist_ok=True)
    for nome, urls in FONTES_QUADRINHO:
        for url in urls:
            try:
                r = requests.get(url, timeout=(5, 20))
                if not r.ok or len(r.content) < 10_000:
                    continue
                tmp = pasta / (nome + ".tmp")
                tmp.write_bytes(r.content)
                if _fonte_valida(tmp):
                    substituir(tmp, pasta / nome)
                    log(f"[i] Fonte de quadrinho baixada: {nome}")
                    return pasta / nome
                tmp.unlink(missing_ok=True)
            except Exception:
                continue
    try:
        marca.touch()
    except OSError:
        pass
    return None


def achar_fonte(caminho: str | None = None) -> str | None:
    candidatos = []
    if caminho:
        candidatos.append(Path(caminho))
    candidatos.append(Path(__file__).with_name("fonte.ttf"))
    pasta = PASTA_DADOS / "fontes"
    if pasta.is_dir():   # o usuário pode largar qualquer .ttf/.otf aqui
        baixadas = {n for n, _ in FONTES_QUADRINHO}
        candidatos += sorted(p for p in pasta.iterdir()
                             if p.suffix.lower() in (".ttf", ".otf") and p.name not in baixadas)
    for c in candidatos:
        if c.exists() and _fonte_valida(c):
            return str(c)
    baixada = baixar_fonte_quadrinho()
    if baixada:
        return str(baixada)
    for c in FONTES_SISTEMA:
        if c.exists() and _fonte_valida(c):
            return str(c)
    return None


class Fonte:
    """Fonte com cache por tamanho e checagem de caracteres que ela não tem."""

    TROCAS = {"“": '"', "”": '"', "„": '"', "‘": "'", "’": "'", "…": "...",
              "—": "-", "–": "-", "～": "~", "〜": "~", "！": "!", "？": "?",
              "，": ",", "。": ".", "：": ":", "；": ";", "（": "(", "）": ")",
              "♡": "♥", "\u3000": " ", "「": '"', "」": '"', "『": '"', "』": '"',
              "・": "·", "♪": "~", "★": "*", "☆": "*", "♥": "<3"}

    def __init__(self, caminho: str | None):
        self.caminho = caminho
        self._dados = Path(caminho).read_bytes() if caminho else None
        self._cache: dict[int, ImageFont.FreeTypeFont] = {}
        self._glifos: dict[str, bool] = {}
        self._ref_vazio = self._assinatura("\U0010FFFD")

    @property
    def proporcao_maiuscula(self) -> float:
        """Altura do 'H' dividida pelo tamanho da fonte (0.65–0.75 em geral)."""
        if not hasattr(self, "_prop"):
            try:
                bb = self.get(100).getbbox("H", anchor="ls")
                self._prop = max(0.5, min(0.9, (bb[3] - bb[1]) / 100))
            except Exception:
                self._prop = 0.72
        return self._prop

    def tamanho_para_maiuscula(self, altura_px: float) -> int:
        return int(round(altura_px / self.proporcao_maiuscula))

    def get(self, tam: int):
        tam = max(4, int(tam))
        if tam not in self._cache:
            if self.caminho:
                f = _abrir_fonte(self.caminho, tam, self._dados)
                try:   # fonte variável (Roboto do Android): força negrito
                    nomes = f.get_variation_names()
                    for alvo in (b"Bold", b"ExtraBold", b"SemiBold", b"Black"):
                        if alvo in nomes:
                            f.set_variation_by_name(alvo)
                            break
                except Exception:
                    pass
                self._cache[tam] = f
            else:
                try:
                    self._cache[tam] = ImageFont.load_default(size=tam)
                except TypeError:
                    self._cache[tam] = ImageFont.load_default()
        return self._cache[tam]

    def _assinatura(self, ch: str):
        try:
            m = self.get(32).getmask(ch)
            return (m.size, bytes(m))
        except Exception:
            return None

    def tem(self, ch: str) -> bool:
        if ch.isspace():
            return True
        if ch not in self._glifos:
            a = self._assinatura(ch)
            self._glifos[ch] = bool(a) and a[0][0] > 0 and a != self._ref_vazio
        return self._glifos[ch]

    def limpar(self, texto: str) -> str:
        """Troca caracteres que a fonte não desenha (senão viram quadradinhos)."""
        saida = []
        for ch in texto:
            if self.tem(ch):
                saida.append(ch)
                continue
            troca = self.TROCAS.get(ch)
            if troca is not None and all(self.tem(c) for c in troca):
                saida.append(troca)
                continue
            base = unicodedata.normalize("NFKD", ch)
            base = "".join(c for c in base if not unicodedata.combining(c))
            if base and all(self.tem(c) for c in base):
                saida.append(base)
        return "".join(saida)


# ==========================================================================
# Estruturas
# ==========================================================================

@dataclass
class Linha:
    x1: int
    y1: int
    x2: int
    y2: int
    texto: str
    conf: float = 1.0

    def __post_init__(self):
        # OCRs devolvem float ou caixas invertidas: normaliza
        x1, x2 = sorted((int(round(self.x1)), int(round(self.x2))))
        y1, y2 = sorted((int(round(self.y1)), int(round(self.y2))))
        self.x1, self.y1, self.x2, self.y2 = x1, y1, x2, y2
        self.texto = str(self.texto)
        self.conf = float(self.conf)

    @property
    def vertical(self) -> bool:
        return (self.y2 - self.y1) > 1.8 * (self.x2 - self.x1) and len(self.texto) > 1

    @property
    def altura(self) -> int:
        """Tamanho aproximado das letras originais."""
        if self.vertical:
            return max(4, self.x2 - self.x1)
        return max(4, self.y2 - self.y1)

    @property
    def centro(self) -> tuple[float, float]:
        return (self.x1 + self.x2) / 2, (self.y1 + self.y2) / 2

    @property
    def corpo(self) -> float:
        """Altura de MAIÚSCULA que o texto traduzido deve ter (em pixels).
        Latino em caixa alta: a própria caixa. Com minúsculas/descendentes a
        caixa vai do topo do 'h' ao pé do 'g' (~0.79 dela é a maiúscula).
        Coreano/japonês/chinês: ~70% da altura do caractere (padrão de scan)."""
        letras = [c for c in self.texto if c.isalpha()]
        latino = letras and all(ord(c) < 0x2E80 for c in letras)
        alt = self.altura_estimada(bool(latino))
        if self.vertical or not latino:
            return alt * 0.70
        if all(c.isupper() for c in letras) or not re.search(r"[gjpqy]", self.texto):
            return alt * 0.97
        return alt * 0.79

    def altura_estimada(self, latino: bool) -> float:
        """Altura de UMA linha de letras. O OCR às vezes devolve numa caixa
        só duas ou três linhas do balão: a altura da caixa dobra e a fonte
        'explode'. Compara com o comprimento por caractere e divide."""
        alt = float(self.altura)
        n = sum(1 for c in self.texto if not c.isspace())
        comp = (self.y2 - self.y1) if self.vertical else (self.x2 - self.x1)
        if latino and not self.vertical:
            if n < 4:
                return alt
            esperado, limite = comp / (0.62 * n), 2.0    # letra ~0.62 da altura
        else:
            if n < 3:
                return alt
            esperado, limite = comp / n, 1.7             # CJK: quadrado
        if esperado > 0 and alt > limite * esperado:
            linhas = max(1, int(round(alt / (esperado * 1.15))))
            alt = max(4.0, alt / linhas)
        return alt


@dataclass
class Regiao:
    """Área onde o texto pode ficar, como máscara numa janela da página."""
    x0: int
    y0: int
    area: np.ndarray            # bool: pode receber texto
    fundo: np.ndarray | None    # bool: fundo liso alcançado pela inundação
    fechada: bool = False


@dataclass
class Grupo:
    linhas: list[Linha]
    tipo: str = "arte"          # "balao" | "liso" | "arte"
    cor: tuple = (255, 255, 255)
    regiao: Regiao | None = None
    original: str = ""
    traducao: str = ""
    tamanho_max: int = 0
    plano: object = None
    tinta: np.ndarray | None = None
    cor_texto: tuple | None = None

    @property
    def caixa(self) -> tuple[int, int, int, int]:
        return (min(l.x1 for l in self.linhas), min(l.y1 for l in self.linhas),
                max(l.x2 for l in self.linhas), max(l.y2 for l in self.linhas))

    @property
    def altura_letra(self) -> int:
        return int(np.median([l.altura for l in self.linhas]))

    @property
    def corpo(self) -> float:
        return float(np.median([l.corpo for l in self.linhas]))

    @property
    def vertical(self) -> bool:
        return sum(l.vertical for l in self.linhas) > len(self.linhas) / 2


# ==========================================================================
# OCR
# ==========================================================================

def pontos_de_corte(img: np.ndarray, fatia: int, sobra: int) -> list[tuple[int, int]]:
    """Fatias para imagens compridas, cortando em faixas sem texto (linhas
    de pixels uniformes) para não partir uma linha de texto ao meio."""
    h = img.shape[0]
    if h <= fatia:
        return [(0, h)]
    variacao = _variacao_linhas(img)
    fatias, y = [], 0
    while y < h:
        alvo = y + fatia
        if alvo >= h:
            fatias.append((y, h))
            break
        janela = variacao[max(y + fatia // 2, alvo - 250):alvo]
        corte = max(y + fatia // 2, alvo - 250) + int(np.argmin(janela)) if len(janela) else alvo
        fatias.append((y, corte))
        y = max(y + 1, corte - sobra)
    return fatias


def _variacao_linhas(img: np.ndarray) -> np.ndarray:
    """Desvio de cor de cada linha de pixels (em blocos: pouca memória)."""
    h = img.shape[0]
    v = np.empty(h, np.float32)
    for i in range(0, h, 2048):
        bloco = img[i:i + 2048, :, 1] if img.ndim == 3 else img[i:i + 2048]
        v[i:i + 2048] = bloco.astype(np.float32).std(axis=1)
    return v


def faixas_de_conteudo(img: np.ndarray, alt_max: int, margem: int = 24,
                       vao: int = 70) -> list[tuple[int, int]]:
    """Faixas horizontais que têm alguma coisa (texto, desenho, balão).
    Linhas de pixels de cor lisa ou degradê horizontal (céu, fundo branco
    do webtoon) ficam de fora: não precisam de OCR. Faixas maiores que
    alt_max são cortadas em lugares sem texto (com sobreposição)."""
    h = img.shape[0]
    ativo = _variacao_linhas(img) > 6
    idx = np.flatnonzero(ativo)
    if len(idx) == 0:
        return []
    bandas, ini, ant = [], int(idx[0]), int(idx[0])
    for i in idx[1:]:
        i = int(i)
        if i - ant > vao:
            bandas.append((ini, ant + 1))
            ini = i
        ant = i
    bandas.append((ini, ant + 1))
    juntas: list[list[int]] = []
    for a, b in bandas:
        a, b = max(0, a - margem), min(h, b + margem)
        if juntas and a <= juntas[-1][1]:
            juntas[-1][1] = max(juntas[-1][1], b)
        else:
            juntas.append([a, b])
    saida = []
    for a, b in juntas:
        if b - a <= alt_max:
            saida.append((a, b))
        else:
            for y0, y1 in pontos_de_corte(img[a:b], alt_max - 60, 60):
                saida.append((a + y0, a + y1))
    return saida


# --------------------------------------------------------------------------
# Repescagem: reler, ampliado e realçado, o texto que a 1ª leitura perdeu
# (medido com OCR real: contraste p/ a cor do balão + ampliação 2-3x levou
# a leitura média de 64% para 77%; texto colorido de 0% para ~85%;
# 'nitidez' piora retícula e por isso NÃO é usada)
# --------------------------------------------------------------------------

def realcar_recorte(rec: np.ndarray, fator_max: float = 3.0) -> tuple[np.ndarray, float]:
    """Transforma o recorte em texto preto no branco (distância de cada
    pixel para a cor do fundo do balão) e amplia. Serve para texto
    colorido, branco no preto, pouco contraste e letra pequena."""
    a = rec.astype(np.int16)
    h, w = a.shape[:2]
    # cor do fundo = moldura do recorte (o recorte tem margem em volta do
    # texto; o miolo pode ter mais letra que fundo)
    b = max(1, min(4, h // 8, w // 8))
    moldura = np.concatenate([a[:b].reshape(-1, 3), a[-b:].reshape(-1, 3),
                              a[:, :b].reshape(-1, 3), a[:, -b:].reshape(-1, 3)])
    fundo = np.median(moldura, axis=0)
    d = dist_cor(rec, fundo).astype(np.float32)
    lim = max(30.0, float(np.percentile(d, 99)))
    g = (255 - np.clip(d * 255 / lim, 0, 255)).astype(np.uint8)
    f = min(fator_max, 3.0 if min(h, w) < 60 else (2.5 if min(h, w) < 120 else 2.0))
    f = max(1.0, min(f, 1800 / max(h, w)))
    im = Image.fromarray(g)
    if f > 1.0:
        im = im.resize((max(1, int(w * f)), max(1, int(h * f))), Image.LANCZOS)
    g2 = np.asarray(im)
    return np.ascontiguousarray(np.stack([g2] * 3, axis=2)), f


def _rotular(mascara: np.ndarray, maximo: int = 400) -> list[np.ndarray]:
    """Componentes conectados de uma máscara pequena (grade)."""
    r = _rotulos(mascara)
    if r is not None:
        n, rot = r
        if n <= 1:
            return []
        # mesma ordem do laço abaixo: pelo 1º pixel de cada componente
        primeiro = np.full(n, rot.size)
        np.minimum.at(primeiro, rot.ravel(), np.arange(rot.size))
        ordem = np.argsort(primeiro[1:])[:maximo] + 1
        return [rot == k for k in ordem]
    resto = mascara.copy()
    comps = []
    while resto.any() and len(comps) < maximo:
        idx = int(np.argmax(resto))
        sem = np.zeros_like(resto)
        sem.flat[idx] = True
        c = propagar(resto, sem, max_iter=500)
        comps.append(c)
        resto &= ~c
    return comps


def parece_texto(img: np.ndarray, x1: int, y1: int, x2: int, y2: int):
    """Texto = várias manchas pequenas de tamanho parecido (letras/sílabas).
    Desenho (cabeça, perna, contorno) = poucas manchas grandes. Manchas que
    encostam na beira do trecho (borda do balão, moldura) são descartadas.
    Devolve a caixa justa das letras, ou None se não parece texto."""
    H, W = img.shape[:2]
    m = 6
    a0, b0, a1, b1 = max(0, x1 - m), max(0, y1 - m), min(W, x2 + m), min(H, y2 + m)
    jan = img[b0:b1, a0:a1].astype(np.int16)
    fora = np.ones(jan.shape[:2], bool)
    fora[y1 - b0:y2 - b0, x1 - a0:x2 - a0] = False
    if fora.sum() < 20:
        return None
    d = dist_cor(img[y1:y2, x1:x2], np.median(jan[fora], axis=0))
    # fundo do balão costuma ser a cor mais comum DENTRO do trecho também
    dentro = img[y1:y2, x1:x2].reshape(-1, 3).astype(np.int16)
    d2 = dist_cor(img[y1:y2, x1:x2], np.median(dentro, axis=0))
    if np.percentile(d2, 50) < np.percentile(d, 50):
        d = d2
    limiar = max(30.0, 0.45 * float(np.percentile(d, 99)))   # adapta a texto borrado/claro
    tinta = d > limiar
    if int(tinta.sum()) < 15:
        return None
    borda = np.zeros_like(tinta)
    borda[0, :] = borda[-1, :] = borda[:, 0] = borda[:, -1] = True
    tinta &= ~propagar(tinta, tinta & borda)             # encosta na beira
    caixas = []
    for c in _rotular(tinta, maximo=150):
        if c.sum() < 4:
            continue
        ys, xs = np.nonzero(c)
        caixas.append((xs.min(), ys.min(), xs.max() + 1, ys.max() + 1, int(c.sum())))
    if len(caixas) < 3:
        return None
    # estrutura = mancha muito maior que a letra típica (contorno do balão,
    # moldura, linha comprida); o resto são as 'letras'
    hm = float(np.median([c[3] - c[1] for c in caixas]))
    wm = float(np.median([c[2] - c[0] for c in caixas]))
    letras = [c for c in caixas if (c[3] - c[1]) <= 3 * hm and (c[2] - c[0]) <= 4 * max(hm, wm)]
    if len(letras) < 4:          # rosto desenhado = 2 olhos + boca (3)
        return None
    total = sum(c[4] for c in letras)
    if max(c[4] for c in letras) >= 0.6 * total:
        return None
    # letras andam em fila: >= 3 manchas na mesma linha (horizontal) ou
    # na mesma coluna (japonês vertical). Rosto (2 olhos + boca) não passa.
    cy = sorted((c[1] + c[3]) / 2 for c in letras)
    cx = sorted((c[0] + c[2]) / 2 for c in letras)

    def em_fila(centros, tol):
        return any(sum(1 for v in centros if abs(v - ref) <= tol) >= 3 for ref in centros)
    if not (em_fila(cy, 0.5 * hm) or em_fila(cx, 0.5 * max(wm, hm))):
        return None
    return (x1 + int(min(c[0] for c in letras)), y1 + int(min(c[1] for c in letras)),
            x1 + int(max(c[2] for c in letras)), y1 + int(max(c[3] for c in letras)))


def regioes_suspeitas(img: np.ndarray, boas: list[Linha], ruins: list[Linha],
                      maximo: int = 12) -> list[tuple[int, int, int, int]]:
    """Trechos com cara de texto (traços de alto contraste sobre fundo liso)
    que a 1ª leitura não cobriu, mais os trechos que ela leu como lixo."""
    H, W = img.shape[:2]
    c = 6 if W < 900 else 8       # página estreita: grade mais fina p/ letra pequena
    regs: list[tuple[int, int, int, int, float]] = []
    for l in ruins:                       # leituras ruins: sempre reler
        m = max(6, (l.y2 - l.y1) // 3)
        regs.append((max(0, l.x1 - m), max(0, l.y1 - m), min(W, l.x2 + m), min(H, l.y2 + m), 1e9))
    Hc, Wc = H // c, W // c
    if Hc >= 3 and Wc >= 3:
        L = (img[:Hc * c, :Wc * c, 0] * 0.299 + img[:Hc * c, :Wc * c, 1] * 0.587
             + img[:Hc * c, :Wc * c, 2] * 0.114).astype(np.float32)
        B = L.reshape(Hc, c, Wc, c)
        mx, mn = B.max(axis=(1, 3)), B.min(axis=(1, 3))
        meio = (mx + mn) / 2
        frac = (B < meio[:, None, :, None]).mean(axis=(1, 3))
        f2 = np.minimum(frac, 1 - frac)
        letra = ((mx - mn) > 55) & (f2 > 0.05) & (f2 < 0.45)
        lido = np.zeros((Hc, Wc), bool)
        for l in boas:
            lido[max(0, l.y1 // c - 1):l.y2 // c + 2, max(0, l.x1 // c - 1):l.x2 // c + 2] = True
        for comp in _rotular(dilatar(letra, 1)):
            cel = comp & letra
            n = int(cel.sum())
            if n < 3:
                continue
            ys, xs = np.nonzero(comp)
            y1, y2, x1, x2 = ys.min() * c, (ys.max() + 1) * c, xs.min() * c, (xs.max() + 1) * c
            hb, wb = y2 - y1, x2 - x1
            if hb < 8 or hb > 500 or wb > 0.95 * W or wb < 10:
                continue
            if n / comp.sum() < 0.3 or (cel & lido).sum() > 0.5 * n:
                continue
            # fundo em volta precisa ser liso (balão, caixa, fundo da página)
            m = 6
            a0, b0, a1, b1 = max(0, x1 - m), max(0, y1 - m), min(W, x2 + m), min(H, y2 + m)
            jan = img[b0:b1, a0:a1].reshape(-1, 3).astype(np.int16)
            dentro = np.zeros((b1 - b0, a1 - a0), bool)
            dentro[y1 - b0:y2 - b0, x1 - a0:x2 - a0] = True
            anel = jan[~dentro.ravel()]
            if len(anel) < 20:
                continue
            med = np.median(anel, axis=0)
            if (np.abs(anel - med).max(axis=1) < 40).mean() < 0.6:
                continue
            justa = parece_texto(img, x1, y1, x2, y2)
            if justa is None:
                continue                  # desenho, não texto: não gasta releitura
            x1, y1, x2, y2 = justa
            # as letras já estão cobertas por leituras boas? então não relê
            cob = np.zeros((y2 - y1, x2 - x1), bool)
            for l in boas:
                a0, b0 = max(0, l.x1 - x1), max(0, l.y1 - y1)
                a1, b1 = min(x2 - x1, l.x2 - x1), min(y2 - y1, l.y2 - y1)
                if a0 < a1 and b0 < b1:
                    cob[b0:b1, a0:a1] = True
            if cob.mean() > 0.6:
                continue
            hb = y2 - y1
            mg = max(8, hb // 4)
            regs.append((max(0, x1 - mg), max(0, y1 - mg), min(W, x2 + mg), min(H, y2 + mg), float(n)))
    regs.sort(key=lambda r: -r[4])
    # trecho marcado duas vezes (leitura ruim + detector) seria relido duas
    # vezes e a fala sairia duplicada: fica só o primeiro
    finais: list[tuple] = []
    for r in regs:
        area = max(1, (r[2] - r[0]) * (r[3] - r[1]))
        if any(max(0, min(r[2], f[2]) - max(r[0], f[0])) * max(0, min(r[3], f[3]) - max(r[1], f[1]))
               > 0.4 * min(area, (f[2] - f[0]) * (f[3] - f[1])) for f in finais):
            continue
        finais.append(r)
    return [r[:4] for r in finais[:maximo]]


def texto_plausivel(texto: str, idioma: str) -> bool:
    """Releitura só vale se parecer texto do idioma (não inventa fala em
    cima de desenho)."""
    letras = [ch for ch in texto if ch.isalpha()]
    if not letras:
        return False
    esperadas = IDIOMAS[idioma][2]
    if esperadas:
        n = len(re.findall(f"[{esperadas}]", texto))
        return n >= 1 and n >= 0.5 * len(letras)
    latinas = [ch for ch in letras if re.match(f"[{LATINO}]", ch)]
    return (len(latinas) >= 3 and len(latinas) >= 0.7 * len(letras)
            and re.search(r"[aeiouyAEIOUY]", texto) is not None)


def leitura_suspeita(l: Linha, idioma: str) -> bool:
    """Sem depender de 'confiança' (o OCR.space não informa): mistura de
    escritas ou poucas letras para o tamanho da caixa = leitura ruim."""
    letras = [ch for ch in l.texto if ch.isalnum()]
    if not letras:
        return True
    esperadas = IDIOMAS[idioma][2]
    if esperadas:
        n = len(re.findall(f"[{esperadas}]", l.texto))
        if n < 0.8 * len(letras):
            return True
        larg, alt = (l.y2 - l.y1, l.x2 - l.x1) if l.vertical else (l.x2 - l.x1, l.y2 - l.y1)
        # CJK: ~1 caractere por 'altura' de caixa; suspeito se veio < metade
        return n < 0.5 * larg / max(alt, 1)
    larg, alt = l.x2 - l.x1, l.y2 - l.y1
    # latino: ~1 letra por 'altura'; suspeito se veio < 40% disso
    return len(letras) < 0.4 * larg / max(alt, 1)


class _Repescagem:
    """Comum aos dois leitores: depois da 1ª leitura, relê ampliado e
    realçado o que ficou de fora ou veio como lixo."""
    repescar = os.environ.get("TRADUTOR_REPESCAGEM", "1") != "0"
    CONF_RUIM = 0.4
    FATOR_MAX = 3.0
    ORCAMENTO = None        # altura total máx. dos recortes (None = sem limite)

    def _pontos(self, texto: str, conf: float = 1.0) -> float:
        """Quanto texto plausível uma leitura tem (para comparar leituras)."""
        if not texto_plausivel(texto, self.idioma):
            return 0.0
        esperadas = IDIOMAS[self.idioma][2] or LATINO
        return len(re.findall(f"[{esperadas}]", texto)) * min(1.0, max(0.05, conf))

    def _ler_recortes(self, recortes: list[np.ndarray]) -> list[list[tuple] | None]:
        raise NotImplementedError

    def _repescagem(self, imgs, resultados):
        if not self.repescar:
            return resultados
        pedidos = []
        for i, (img, (linhas, ok)) in enumerate(zip(imgs, resultados)):
            if not ok:
                continue
            boas, ruins = [], []
            for l in linhas:
                ok_l = (texto_plausivel(l.texto, self.idioma) and l.conf >= self.CONF_RUIM
                        and not leitura_suspeita(l, self.idioma))
                (boas if ok_l else ruins).append(l)
            for ordem, caixa in enumerate(regioes_suspeitas(img, boas, ruins)):
                pedidos.append((ordem, i, caixa))
        pedidos.sort(key=lambda p: p[0])          # o mais suspeito de cada página primeiro
        pedidos = [(i, caixa) for _, i, caixa in pedidos]
        if not pedidos:
            return resultados
        recortes, fatores, escolhidos, altura = [], [], [], 0
        for i, (x0, y0, x1, y1) in pedidos:      # já em ordem de prioridade
            rec, f = realcar_recorte(imgs[i][y0:y1, x0:x1], self.FATOR_MAX)
            if self.ORCAMENTO is not None and altura + rec.shape[0] > self.ORCAMENTO:
                continue                          # teto de custo (nuvem)
            altura += rec.shape[0] + 40
            recortes.append(rec)
            fatores.append(f)
            escolhidos.append((i, (x0, y0, x1, y1)))
        pedidos = escolhidos
        if not pedidos:
            return resultados
        try:
            lidos = self._ler_recortes(recortes)
        except Exception as e:
            log(f"[!] Repescagem falhou ({e!r}); fica a 1ª leitura.")
            return resultados
        novos = [list(l) for l, _ in resultados]
        recuperados = 0
        for (i, (x0, y0, x1, y1)), f, achados in zip(pedidos, fatores, lidos):
            validas = [Linha(x0 + a / f, y0 + b / f, x0 + c / f, y0 + d / f, t, conf)
                       for a, b, c, d, t, conf in (achados or [])
                       if texto_plausivel(t, self.idioma) and conf >= 0.3]
            if not validas:
                continue
            antigas = [l for l in novos[i] if x0 <= l.centro[0] <= x1 and y0 <= l.centro[1] <= y1]
            # só troca se a releitura for melhor que o que já havia ali
            if sum(self._pontos(l.texto, l.conf) for l in validas) <= \
                    1.05 * sum(self._pontos(l.texto, l.conf) for l in antigas):
                continue
            novos[i] = [l for l in novos[i] if l not in antigas] + validas
            recuperados += 1
        if recuperados:
            log(f"   repescagem: {recuperados} trecho(s) relido(s) ampliado(s)")
        return [(remover_duplicadas(n), ok) for n, (_, ok) in zip(novos, resultados)]


def _instalar_substitutos():
    """O EasyOCR importa scikit-image e python-bidi, mas para imagens já
    carregadas e para estes idiomas não usa de verdade. No Termux esses
    dois são difíceis de instalar: se faltarem, entra um substituto mínimo."""
    import types
    try:
        import skimage.io  # noqa: F401
    except ImportError:
        sk = types.ModuleType("skimage")
        skio = types.ModuleType("skimage.io")
        skio.imread = lambda caminho, *a, **k: np.array(Image.open(caminho).convert("RGB"))
        sk.io = skio
        sys.modules.setdefault("skimage", sk)
        sys.modules.setdefault("skimage.io", skio)
    for nome, partes in (("shapely", ("geometry",)), ("pyclipper", ())):
        # usados só pelo detector DBNet; o padrão (CRAFT) não precisa
        try:
            __import__(nome)
        except ImportError:
            mod = types.ModuleType(nome)

            def _falta(*a, _n=nome, **k):
                raise ImportError(f"{_n} não está instalado")
            mod.__getattr__ = lambda attr, _f=_falta: _f
            sys.modules.setdefault(nome, mod)
            for sub in partes:
                sm = types.ModuleType(f"{nome}.{sub}")
                sm.__getattr__ = lambda attr, _f=_falta: _f
                setattr(mod, sub, sm)
                sys.modules.setdefault(f"{nome}.{sub}", sm)
    try:
        import bidi  # noqa: F401
    except ImportError:
        bd = types.ModuleType("bidi")
        alg = types.ModuleType("bidi.algorithm")
        alg.get_display = bd.get_display = lambda t, *a, **k: t
        bd.algorithm = alg
        sys.modules.setdefault("bidi", bd)
        sys.modules.setdefault("bidi.algorithm", alg)


class LeitorLocal(_Repescagem):
    """EasyOCR no próprio aparelho (PC ou Termux): sem limite de pedidos.
    No japonês usa manga-ocr se estiver instalado."""
    nome = "easyocr"

    def __init__(self, idioma: str):
        _instalar_substitutos()
        import easyocr
        try:
            import torch
            gpu = torch.cuda.is_available()
            if not gpu:
                n = os.cpu_count() or 1
                # celular: todos os núcleos esquentam e o Android corta a CPU
                torch.set_num_threads(max(1, min(4, n) if no_celular() else n))
        except Exception:
            gpu = False
        self.idioma = idioma
        self.falhou = False
        log(f"[i] Carregando EasyOCR ({'GPU' if gpu else 'CPU'}). Na 1ª vez baixa os modelos (~100 MB)...")
        self.reader = easyocr.Reader(IDIOMAS[idioma][0], gpu=gpu, verbose=False)
        self.manga_ocr = None
        if idioma == "ja":
            try:
                from manga_ocr import MangaOcr
                self.manga_ocr = MangaOcr()
                log("[i] manga-ocr ativado para japonês.")
            except Exception:
                log("[i] manga-ocr não instalado (pip install manga-ocr melhora o japonês).")

    _aceita_ajustes = True

    def _readtext(self, img: np.ndarray, largura_pagina: int | None = None):
        """readtext com ajustes para letra pequena. O padrão do EasyOCR
        (min_size=20) descarta caixas pequenas: legendas, notas, falas
        miúdas. mag_ratio só amplia página estreita (custo quase igual ao
        de uma página normal)."""
        w = largura_pagina or img.shape[1]
        mag = 1.6 if w < 700 else (1.25 if w < 1000 else 1.0)
        if self._aceita_ajustes:
            try:
                return self.reader.readtext(img, paragraph=False, min_size=8,
                                            text_threshold=0.6, low_text=0.35,
                                            mag_ratio=mag)
            except TypeError:                 # EasyOCR antigo
                LeitorLocal._aceita_ajustes = False
        return self.reader.readtext(img, paragraph=False)

    def _primeira(self, img: np.ndarray) -> tuple[list[Linha], bool]:
        falhou = False
        linhas: list[Linha] = []
        # só as faixas com conteúdo: no celular isso corta muito o tempo
        for y, y_fim in faixas_de_conteudo(img, 1800):
            try:
                res = self._readtext(img[y:y_fim])
            except Exception as e:
                log(f"[!] EasyOCR falhou: {e}")
                falhou = True
                res = []
            for caixa, texto, conf in res:
                if conf < 0.15 or not str(texto).strip():
                    continue
                xs = [p[0] for p in caixa]
                ys = [p[1] for p in caixa]
                linhas.append(Linha(min(xs), min(ys) + y, max(xs), max(ys) + y,
                                    str(texto).strip(), float(conf)))
        return remover_duplicadas(linhas), not falhou

    def _ler_recortes(self, recortes):
        saida = []
        for rec in recortes:
            achados = []
            # recorte já vem ampliado: sem mag_ratio extra
            for caixa, texto, conf in self._readtext(rec, largura_pagina=10_000):
                xs = [p[0] for p in caixa]
                ys = [p[1] for p in caixa]
                achados.append((min(xs), min(ys), max(xs), max(ys), str(texto).strip(), float(conf)))
            saida.append(achados)
        return saida

    def ler_paginas(self, imgs: list[np.ndarray]) -> list[tuple[list[Linha], bool]]:
        return self._repescagem(imgs, [self._primeira(img) for img in imgs])

    def ler(self, img: np.ndarray) -> list[Linha]:
        (linhas, ok), = self.ler_paginas([img])
        self.falhou = not ok
        return linhas

    def reler(self, img: np.ndarray, grupo: Grupo) -> str | None:
        if not self.manga_ocr:
            return None
        x1, y1, x2, y2 = grupo.caixa
        recorte = img[max(0, y1 - 4):y2 + 4, max(0, x1 - 4):x2 + 4]
        if recorte.size == 0:
            return None
        try:
            return self.manga_ocr(Image.fromarray(recorte))
        except Exception:
            return None


class LeitorNuvem(_Repescagem):
    """OCR pela API grátis do OCR.space (leve: roda no celular).

    Economiza pedidos: manda só as faixas com conteúdo e junta faixas de
    várias páginas numa única imagem por pedido (o limite grátis é de
    500 pedidos por dia por internet, não por página).
    Chave grátis em https://ocr.space/ocrapi.
    """
    nome = "ocrspace"
    junta_paginas = True          # várias páginas por pedido: vale pré-ler em bloco
    FATOR_MAX = 2.0               # recortes ampliados 2x (3x quase não ganha e custa mais)
    try:
        PROPORCAO = max(0.0, float(os.environ.get("TRADUTOR_REPESCAGEM_PROPORCAO", "1.0")))
    except ValueError:
        PROPORCAO = 1.0
    URL = "https://api.ocr.space/parse/image"
    CODIGOS = {"ko": "kor", "ja": "jpn", "zh": "chs", "zh-tw": "cht", "en": "eng"}
    LIMITE_BYTES = 1_000_000      # plano grátis: até 1 MB por imagem
    # altura de cada imagem montada (2 páginas de mangá cabem). A API não
    # documenta limite de dimensão, só 1 MB; dá p/ ajustar pela variável.
    try:
        ALTURA_MAX = max(800, int(os.environ.get("TRADUTOR_OCR_ALTURA", "2800")))
    except ValueError:
        ALTURA_MAX = 2800
    LARGURA_MAX = 2400
    LIMITE_AMPLIAR = 1100         # página estreita é ampliada até esta largura
    SEPARADOR = 40               # faixa branca entre pedaços montados
    INTERVALO = 3.0               # segundos entre pedidos (evita erro 429)
    _ultimo = 0.0
    _motor2_ruim: set = set()     # idiomas que o motor 2 recusou nesta sessão

    def __init__(self, idioma: str, chave: str | None):
        import requests
        self.requests = requests
        self.idioma = idioma
        self.chave = (chave or os.environ.get("OCRSPACE_KEY") or ler_chave_salva()
                      or "helloworld")
        self.esgotado = False
        self.falhou = False
        self.pedidos = 0
        if self.chave == "helloworld":
            log("[!] Usando a chave de DEMONSTRAÇÃO do OCR.space (vive esgotada). "
                "Pegue uma grátis em https://ocr.space/ocrapi e salve com:\n"
                "    python tradutor_manga.py chave SUA_CHAVE")
        else:
            log(f"[i] Chave do OCR.space: {self.chave[:4]}...{self.chave[-3:]}")

    def _comprimir(self, pedaco: np.ndarray) -> tuple[bytes, float]:
        pil = Image.fromarray(pedaco)
        escala = 1.0
        lado = max(self.ALTURA_MAX, self.LARGURA_MAX)
        if max(pil.size) > lado:
            escala = lado / max(pil.size)
        while True:
            img = pil if escala == 1.0 else pil.resize(
                (max(1, int(pil.width * escala)), max(1, int(pil.height * escala))),
                Image.LANCZOS)
            for q in (90, 82, 72):
                buf = io.BytesIO()
                img.save(buf, "JPEG", quality=q)
                if buf.tell() <= self.LIMITE_BYTES:
                    return buf.getvalue(), escala
            escala *= 0.85

    def _chamar(self, dados: bytes, motor: int) -> dict:
        espera_limite, espera_rede = 10, 5
        for tentativa in range(5):
            falta = self.INTERVALO - (time.time() - LeitorNuvem._ultimo)
            if falta > 0:
                time.sleep(falta)
            LeitorNuvem._ultimo = time.time()
            self.pedidos += 1
            try:
                r = self.requests.post(self.URL, timeout=(15, 120),
                    files={"file": ("pagina.jpg", dados, "image/jpeg")},
                    data={"apikey": self.chave, "language": self.CODIGOS[self.idioma],
                          "isOverlayRequired": "true", "OCREngine": str(motor),
                          "detectOrientation": "false",
                          "scale": "true"})   # servidor amplia letra pequena
            except (self.requests.ConnectionError, self.requests.Timeout) as e:
                log(f"[i] Sem conexão com o OCR.space ({type(e).__name__}). "
                    f"Tentando de novo em {espera_rede}s...")
                time.sleep(espera_rede)
                espera_rede = min(espera_rede * 2, 60)
                continue
            if r.status_code == 403:
                self.esgotado = True
                raise RuntimeError("OCR.space recusou a chave ou a cota do dia "
                                   "acabou (403).")
            if r.status_code == 429 or r.status_code >= 500:
                try:
                    pausa = int(r.headers.get("Retry-After", espera_limite))
                except ValueError:
                    pausa = espera_limite
                log(f"[i] OCR.space pediu calma ({r.status_code}). Esperando {pausa}s...")
                time.sleep(min(pausa, 120))
                espera_limite = min(espera_limite * 2, 60)
                continue
            r.raise_for_status()
            try:
                return r.json()
            except ValueError:
                raise RuntimeError("OCR.space respondeu algo que não é JSON.")
        if espera_limite > 10:
            self.esgotado = True
        raise RuntimeError("OCR.space não respondeu depois de várias tentativas.")

    def _ocr_imagem(self, img: np.ndarray, comprimido=None) -> list[tuple] | None:
        """Um pedido. Devolve linhas (x1,y1,x2,y2,texto) na escala de img,
        ou None se falhou."""
        if self.esgotado:
            return None
        dados, escala = comprimido or self._comprimir(img)
        resp = None
        motores = (1,) if self.idioma in LeitorNuvem._motor2_ruim else (2, 1)
        for motor in motores:       # motor 2 lê melhor CJK e texto vertical
            try:
                resp = self._chamar(dados, motor)
            except Exception as e:
                log(f"[!] Erro no OCR: {e}")
                return None
            if not resp.get("IsErroredOnProcessing"):
                break
            msg = str(resp.get("ErrorMessage"))
            log(f"[!] OCR.space (motor {motor}): {msg[:150]}")
            resp = None
            if "maximum" in msg.lower() and "times" in msg.lower():
                self.esgotado = True
                return None
            if motor == 2 and re.search(r"language|E20\d", msg, re.I):
                LeitorNuvem._motor2_ruim.add(self.idioma)   # não insiste no motor 2
        if resp is None:
            return None
        saida = []
        for res in resp.get("ParsedResults") or []:
            for ln in (res.get("TextOverlay") or {}).get("Lines") or []:
                for x1, y1, x2, y2, texto in separar_por_vaos(ln, self.idioma):
                    saida.append((x1 / escala, y1 / escala, x2 / escala, y2 / escala, texto))
        return saida

    VAO = 160                     # espaço entre pedaços lado a lado
    # Lado a lado barateia, mas medido com OCR real a leitura PIORA (o OCR
    # se confunde com colunas): por padrão, um pedaço por fileira.
    LADO_A_LADO = os.environ.get("TRADUTOR_OCR_LADO_A_LADO", "0") == "1"

    def _arrumar(self, dims: list[tuple[int, int]]):
        """Arruma pedaços (alt, larg) em prateleiras: lado a lado enquanto
        couber na largura, depois a próxima fileira. Devolve posições
        (x, y) e o tamanho total (alt, larg)."""
        pos, x, y, alt_fileira, larg_total = [], 0, 0, 0, 0
        for h, w in dims:
            if x > 0 and (not self.LADO_A_LADO or x + w > self.LARGURA_MAX):
                y += alt_fileira + self.SEPARADOR
                x, alt_fileira = 0, 0
            pos.append((x, y))
            x += w + self.VAO
            alt_fileira = max(alt_fileira, h)
            larg_total = max(larg_total, x - self.VAO)
        return pos, (y + alt_fileira, larg_total)

    def _ler_pedacos(self, pecas: list[np.ndarray]) -> list[tuple[list[tuple], bool]]:
        """Lê vários pedaços de imagem gastando o mínimo de pedidos: junta
        pedaços (de qualquer página) lado a lado e em fileiras, em imagens
        de até ALTURA_MAX x LARGURA_MAX, nunca reduzindo a resolução.
        Devolve, por pedaço, linhas nas coordenadas do próprio pedaço."""
        linhas: list[list[tuple]] = [[] for _ in pecas]
        ok = [True] * len(pecas)

        def montar(lote):
            pos, (alt, larg) = self._arrumar([pecas[i].shape[:2] for i in lote])
            tela = np.full((alt, larg, 3), 255, np.uint8)
            caixas = []
            for i, (x, y) in zip(lote, pos):
                h, w = pecas[i].shape[:2]
                tela[y:y + h, x:x + w] = pecas[i]
                caixas.append((x, y, x + w, y + h, i))
            return tela, caixas

        def processar(lote, comp):
            tela, caixas = montar(lote)
            res = self._ocr_imagem(tela, comp)
            if res is None:
                for i in lote:
                    ok[i] = False
                return
            for x1, y1, x2, y2, texto in res:
                cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
                for a0, b0, a1, b1, i in caixas:
                    if a0 - 4 <= cx <= a1 + 4 and b0 - 4 <= cy <= b1 + 4:
                        linhas[i].append((max(x1, a0) - a0, max(y1, b0) - b0,
                                          min(x2, a1) - a0, min(y2, b1) - b0, texto))
                        break

        def enviar(lote):
            if len(lote) > 1:
                tela, _ = montar(lote)
                comp = self._comprimir(tela)
                if comp[1] < 0.999:
                    # juntar exigiria diminuir a imagem (pior leitura):
                    # manda em duas partes sem perder resolução
                    meio = len(lote) // 2
                    enviar(lote[:meio])
                    enviar(lote[meio:])
                    return
                processar(lote, comp)
            else:
                processar(lote, None)

        lote: list[int] = []
        for i, p in enumerate(pecas):
            if lote:
                _, (alt, larg) = self._arrumar([pecas[j].shape[:2] for j in lote + [i]])
                if alt > self.ALTURA_MAX or larg > self.LARGURA_MAX:
                    enviar(lote)
                    lote = []
            lote.append(i)
        if lote:
            enviar(lote)
        return list(zip(linhas, ok))

    def ler_paginas(self, imgs: list[np.ndarray]) -> list[tuple[list[Linha], bool]]:
        """Lê várias páginas: só as faixas com conteúdo, juntas em poucos
        pedidos; depois a repescagem relê ampliado o que ficou de fora."""
        pedacos = []                    # (página, y0, y1, ampliação)
        for i, img in enumerate(imgs):
            # página estreita (letra pequena): amplia antes de mandar
            f = min(1.6, self.LIMITE_AMPLIAR / img.shape[1]) if img.shape[1] < 800 else 1.0
            f = max(1.0, f)
            for a, b in faixas_de_conteudo(img, int(self.ALTURA_MAX / f)):
                pedacos.append((i, a, b, f))
        antes = self.pedidos
        pecas = []
        for i, a, b, f in pedacos:
            p = imgs[i][a:b]
            if f > 1.0:
                im = Image.fromarray(p)
                p = np.asarray(im.resize((int(im.width * f), int(im.height * f)), Image.BICUBIC))
            pecas.append(p)
        res = self._ler_pedacos(pecas)
        del pecas
        gastos = self.pedidos - antes
        linhas: list[list[Linha]] = [[] for _ in imgs]
        ok = [True] * len(imgs)
        for (i, a, _, f), (achados, deu) in zip(pedacos, res):
            if not deu:
                ok[i] = False
            for x1, y1, x2, y2, texto in achados:
                linhas[i].append(Linha(x1 / f, y1 / f + a, x2 / f, y2 / f + a, texto, 1.0))
        resultados = [(remover_duplicadas(l), k) for l, k in zip(linhas, ok)]
        if self.esgotado:
            return resultados
        # repescagem gasta no máximo PROPORCAO x os pedidos da 1ª leitura
        # (com a economia de faixas, o total ainda fica abaixo de 1 pedido
        # por página; ajustável por TRADUTOR_REPESCAGEM_PROPORCAO)
        self.ORCAMENTO = max(1, round(gastos * self.PROPORCAO)) * self.ALTURA_MAX
        return self._repescagem(imgs, resultados)

    def _ler_recortes(self, recortes):
        return [[(x1, y1, x2, y2, t, 1.0) for x1, y1, x2, y2, t in achados] if deu else None
                for achados, deu in self._ler_pedacos(recortes)]

    def ler(self, img: np.ndarray) -> list[Linha]:
        (linhas, ok), = self.ler_paginas([img])
        self.falhou = not ok
        if self.esgotado and not ok:
            log("[!] Cota do OCR.space esgotada: página fica sem tradução.")
        return linhas

    def reler(self, img, grupo):
        return None


def separar_por_vaos(ln: dict, idioma: str) -> list[tuple]:
    """O OCR.space às vezes junta numa 'linha' falas de dois balões lado a
    lado. Usa as caixas das palavras e corta onde o vão é grande."""
    try:
        palavras = [(float(p["Left"]), float(p["Top"]), float(p["Left"]) + float(p["Width"]),
                     float(p["Top"]) + float(p["Height"]), str(p.get("WordText", "")))
                    for p in (ln.get("Words") or [])]
    except (KeyError, TypeError, ValueError):
        return []
    if not palavras:
        return []
    palavras.sort(key=lambda p: p[0])
    alt = float(np.median([p[3] - p[1] for p in palavras]))
    grupos = [[palavras[0]]]
    for p in palavras[1:]:
        if p[0] - grupos[-1][-1][2] > 1.8 * alt:
            grupos.append([p])
        else:
            grupos[-1].append(p)
    sep = IDIOMAS[idioma][3] or ""
    saida = []
    for gr in grupos:
        if len(grupos) == 1:
            texto = (ln.get("LineText") or "").strip() or sep.join(p[4] for p in gr)
        else:
            texto = sep.join(p[4] for p in gr).strip()
        if texto:
            saida.append((min(p[0] for p in gr), min(p[1] for p in gr),
                          max(p[2] for p in gr), max(p[3] for p in gr), texto))
    return saida


def easyocr_disponivel() -> bool:
    if sys.modules.get("easyocr") is not None:
        return True
    try:
        import importlib.util
        return importlib.util.find_spec("easyocr") is not None
    except Exception:
        return False


def criar_leitor(idioma: str, ocr: str = "auto", chave: str | None = None):
    """auto: EasyOCR se estiver instalado (sem limite); se não houver ou se
    falhar ao carregar, usa o OCR.space (nuvem)."""
    if ocr in ("auto", "local") and (ocr == "local" or easyocr_disponivel()):
        try:
            leitor = LeitorLocal(idioma)
            log("[i] Leitura de texto: EasyOCR (local, sem limite de pedidos)")
            return leitor
        except Exception as e:
            if ocr == "local":
                raise
            log(f"[!] EasyOCR não carregou ({str(e)[:120]}). Usando a nuvem.")
    log("[i] Leitura de texto: OCR.space (nuvem)")
    return LeitorNuvem(idioma, chave)


def _sobreposicao(a: Linha, b: Linha) -> float:
    ix = max(0, min(a.x2, b.x2) - max(a.x1, b.x1))
    iy = max(0, min(a.y2, b.y2) - max(a.y1, b.y1))
    area = lambda l: max(1, (l.x2 - l.x1) * (l.y2 - l.y1))
    return ix * iy / min(area(a), area(b))


def remover_duplicadas(linhas: list[Linha]) -> list[Linha]:
    """Tira linhas lidas duas vezes na emenda entre fatias."""
    linhas = sorted(linhas, key=lambda l: (-l.conf, -(l.x2 - l.x1) * (l.y2 - l.y1)))
    res: list[Linha] = []
    for l in linhas:
        if all(_sobreposicao(l, r) < 0.5 for r in res):
            res.append(l)
    return res


class CacheOCR:
    """Guarda o resultado do OCR por imagem: refazer não gasta cota."""

    def __init__(self):
        self.pasta = PASTA_DADOS / "cache_ocr"

    def chave(self, img: np.ndarray, idioma: str, leitor: str) -> str:
        h = hashlib.sha1(img.tobytes())
        h.update(f"{img.shape}|{idioma}|{leitor}".encode())
        return h.hexdigest()

    def get(self, k: str) -> list[Linha] | None:
        dados = ler_json(self.pasta / f"{k}.json", None)
        if not isinstance(dados, list):
            return None
        try:
            return [Linha(*d) for d in dados]
        except (TypeError, ValueError):
            return None                   # cache velho/corrompido: lê de novo

    def put(self, k: str, linhas: list[Linha]):
        try:
            salvar_json(self.pasta / f"{k}.json",
                        [[l.x1, l.y1, l.x2, l.y2, l.texto, l.conf] for l in linhas])
        except OSError:
            pass


def filtrar_ruido(linhas: list[Linha], idioma: str, largura_img: int,
                  altura_img: int | None = None) -> list[Linha]:
    """Descarta lixo do OCR (letras de outras escritas, caixas absurdas).
    Caixas que saem da página (arredondamento de escala do OCR) são
    recortadas; fora dela de todo, descartadas."""
    esperado = re.compile(f"[{IDIOMAS[idioma][2]}{LATINO}0-9]")
    saida = []
    for l in linhas:
        if altura_img is not None:
            x1, x2 = max(0, l.x1), min(largura_img, l.x2)
            y1, y2 = max(0, l.y1), min(altura_img, l.y2)
            if x2 <= x1 or y2 <= y1:
                continue
            l = Linha(x1, y1, x2, y2, l.texto, l.conf)
        w, h = l.x2 - l.x1, l.y2 - l.y1
        if w < 3 or h < 5 or w > largura_img * 0.98:
            continue
        letras = [c for c in l.texto if c.isalnum()]
        if letras:
            bons = sum(1 for c in letras if esperado.match(c))
            if bons / len(letras) < 0.5:
                continue
            texto = "".join(c for c in l.texto
                            if not c.isalnum() or esperado.match(c))
        else:
            texto = l.texto
        texto = " ".join(texto.split())
        if texto:
            saida.append(Linha(l.x1, l.y1, l.x2, l.y2, texto, l.conf))
    return saida


# ==========================================================================
# Tradução
# ==========================================================================

_CACHE_TRAD: dict[str, str] | None = None
_TRAVA_TRAD = threading.Lock()
LIMITE_CACHE_TRAD = 60_000


def _cache_traducao() -> dict[str, str]:
    """Cache único por processo (vários idiomas não se sobrescrevem)."""
    global _CACHE_TRAD
    if _CACHE_TRAD is None:
        _CACHE_TRAD = ler_json(PASTA_DADOS / "cache_traducao.json", {})
        if not isinstance(_CACHE_TRAD, dict):
            _CACHE_TRAD = {}
    return _CACHE_TRAD


_CACHE_TRAD_GRAVADO = 0.0
_CACHE_TRAD_SUJO = False


def _gravar_cache_traducao(forcar: bool = True):
    """Grava o cache de traduções. forcar=False: no máximo a cada 30 s (o
    arquivo tem milhares de frases; regravar a cada página pesa no celular).
    O fim do capítulo e a saída do programa gravam o que faltou."""
    global _CACHE_TRAD_GRAVADO, _CACHE_TRAD_SUJO
    if not forcar:
        _CACHE_TRAD_SUJO = True
        if time.time() - _CACHE_TRAD_GRAVADO < 30:
            return
    elif not _CACHE_TRAD_SUJO:
        return
    with _TRAVA_TRAD:
        _CACHE_TRAD_GRAVADO = time.time()
        _CACHE_TRAD_SUJO = False
        c = _cache_traducao()
        if len(c) > LIMITE_CACHE_TRAD:            # mantém só os mais recentes
            for k in list(c)[:len(c) - LIMITE_CACHE_TRAD]:
                del c[k]
        try:
            salvar_json(PASTA_DADOS / "cache_traducao.json", dict(c))
        except OSError:
            pass


atexit.register(_gravar_cache_traducao)


class Intraduzivel(Exception):
    """Todos os serviços devolveram o texto igual (ex.: 'ㅋㅋㅋ', nomes)."""


INTRADUZIVEL = "\x00"        # marca no cache: manter o original, não é falha


class Tradutor:
    """Vários tradutores grátis com troca automática e cache em disco.

      0. deepl    — só com --tradutor deepl (TRADUTOR_MOTOR) + DEEPL_KEY
      1. gtx      — endpoint do Google usado pelo app/extensão
      2. google   — Google Tradutor via deep-translator
      3. mymemory — MyMemory (outra empresa; ~5 mil caracteres/dia grátis)
    Um serviço que recusa fica 10 minutos de castigo.
    """
    INTERVALO = 1.0
    MAX_CHARS = 900               # pedido por GET: não pode ser enorme
    CASTIGO = 600

    def __init__(self, origem: str, destino: str = "pt"):
        import requests
        self.requests = requests
        self.origem = IDIOMAS[origem][1]
        self.destino = destino
        self.idioma_origem = origem
        self.cache = _cache_traducao()
        self._ultimo: dict[str, float] = {}
        self._bloqueado_ate: dict[str, float] = {}
        self._seguidas: dict[str, int] = {}
        self._google = None
        self.falhou = False
        self.servicos = [("gtx", self._gtx), ("google", self._deep_google),
                         ("mymemory", self._mymemory)]
        self.motor = "auto"
        self.deepl_chave = os.environ.get("DEEPL_KEY", "").strip()
        if (os.environ.get("TRADUTOR_MOTOR") or "auto").lower() == "deepl":
            if self.deepl_chave:
                self.motor = "deepl"
                self.servicos.insert(0, ("deepl", self._deepl))
            else:
                log("[!] --tradutor deepl sem a variável DEEPL_KEY: usando os grátis.")

    def _k(self, t: str) -> str:
        # o motor entra na chave (igual ao app): DeepL não reaproveita o gtx
        pre = "" if self.motor == "auto" else f"{self.motor}|"
        return f"{pre}{self.origem}|{self.destino}|{t}"

    # --- serviços ---
    def _deepl(self, texto: str) -> str:
        """Uma fala por linha, todas num pedido (mesmo número de linhas na volta)."""
        host = "api-free.deepl.com" if self.deepl_chave.endswith(":fx") else "api.deepl.com"
        alvo = {"pt": "PT-BR", "en": "EN-US"}.get(self.destino.lower(),
                                                  self.destino.split("-")[0].upper())
        r = self.requests.post(f"https://{host}/v2/translate",
                               headers={"Authorization": f"DeepL-Auth-Key {self.deepl_chave}"},
                               json={"text": texto.split("\n"),
                                     "source_lang": self.origem.split("-")[0].upper(),
                                     "target_lang": alvo},
                               timeout=(10, 60))
        erro = {401: "chave inválida", 403: "chave inválida", 456: "cota do mês esgotada",
                429: "limite de pedidos; tente mais tarde"}.get(r.status_code)
        if erro:
            raise RuntimeError(f"DeepL: {erro}")
        r.raise_for_status()
        saida = [t["text"].replace("\n", " ") for t in r.json()["translations"]]
        if not any(s.strip() for s in saida):
            raise RuntimeError("resposta vazia")
        return "\n".join(saida)

    def _gtx(self, texto: str) -> str:
        r = self.requests.get(
            "https://translate.googleapis.com/translate_a/single",
            params={"client": "gtx", "sl": self.origem, "tl": self.destino,
                    "dt": "t", "q": texto},
            headers={"User-Agent": "Mozilla/5.0"}, timeout=(10, 30))
        r.raise_for_status()
        saida = "".join(seg[0] for seg in r.json()[0] if seg and seg[0])
        if not saida.strip():
            raise RuntimeError("resposta vazia")
        return saida

    def _deep_google(self, texto: str) -> str:
        if self._google is None:
            from deep_translator import GoogleTranslator
            self._google = GoogleTranslator(source=self.origem, target=self.destino)
        saida = self._google.translate(texto)
        if not saida:
            raise RuntimeError("resposta vazia")
        return saida

    def _mymemory(self, texto: str) -> str:
        pedacos, atual = [], []
        for linha in texto.split("\n"):
            if atual and len("\n".join(atual + [linha])) > 450:
                pedacos.append("\n".join(atual))
                atual = []
            atual.append(linha[:450])
        if atual:
            pedacos.append("\n".join(atual))
        saida = []
        for p in pedacos:
            r = self.requests.get("https://api.mymemory.translated.net/get",
                                  params={"q": p, "langpair": f"{self.origem}|{self.destino}"},
                                  timeout=(10, 30))
            r.raise_for_status()
            j = r.json()
            trad = (j.get("responseData") or {}).get("translatedText") or ""
            if (str(j.get("responseStatus")) not in ("200", "None")
                    or "MYMEMORY WARNING" in trad.upper()
                    or "QUERY LENGTH LIMIT" in trad.upper() or not trad.strip()):
                raise RuntimeError(f"MyMemory: {j.get('responseDetails') or trad[:80]}")
            saida.append(trad)
        return "\n".join(saida)

    def _pedido(self, texto: str, lote: bool = False) -> str:
        """lote=True: tentativa rápida (sem esperar); se falhar, o chamador
        tenta fala por fala."""
        if getattr(self, "_fora_ate", 0) > time.time():
            raise RuntimeError("nenhum tradutor aceitou o pedido agora (aguardando).")
        sem_traduzir = 0
        for rodada in range(1 if lote else 2):
            for nome, func in self.servicos:
                if self._bloqueado_ate.get(nome, 0) > time.time():
                    continue
                falta = self.INTERVALO - (time.time() - self._ultimo.get(nome, 0))
                if falta > 0:
                    time.sleep(falta)
                self._ultimo[nome] = time.time()
                try:
                    saida = func(texto)
                    if self._nao_traduziu(texto, saida):
                        sem_traduzir += 1
                        log(f"[i] Tradutor '{nome}' devolveu sem traduzir. Tentando o próximo...")
                        continue
                    self._ultimo_sucesso = time.time()
                    self._seguidas[nome] = 0
                    return saida
                except Exception as e:
                    log(f"[i] Tradutor '{nome}' falhou ({str(e)[:90]}). Tentando o próximo...")
                    if not lote:
                        # castigo só depois de 2 falhas seguidas (1 pode ser da fala)
                        self._seguidas[nome] = self._seguidas.get(nome, 0) + 1
                        if self._seguidas[nome] >= 2:
                            self._bloqueado_ate[nome] = time.time() + self.CASTIGO
            if sem_traduzir:
                raise Intraduzivel(texto)      # quem respondeu devolveu igual
            if lote:
                raise RuntimeError("o lote falhou")
            if time.time() - getattr(self, "_ultimo_sucesso", 0) < 60:
                break         # outras falas estão passando: problema só desta
            if rodada == 0:
                log("[i] Todos os tradutores recusaram. Esperando 30s...")
                time.sleep(30)
                self._bloqueado_ate.clear()
                self._seguidas.clear()
        # queda geral: não fica esperando fala por fala; desiste rápido por 1 min
        if time.time() - getattr(self, "_ultimo_sucesso", 0) >= 60:
            self._fora_ate = time.time() + 60
        raise RuntimeError("nenhum tradutor aceitou o pedido agora.")

    def _nao_traduziu(self, entrada: str, saida: str) -> bool:
        """Coreano/japonês/chinês que volta ainda na escrita original."""
        letras = IDIOMAS[self.idioma_origem][2]
        if not letras or self.destino in ("ko", "ja", "zh-CN", "zh-TW", "zh"):
            return False
        n = len(re.findall(f"[{letras}]", saida))
        return n > 0.3 * max(1, len(re.sub(r"\s", "", saida)))

    def _suspeita(self, entrada: str, saida: str) -> bool:
        """Tradução sem letras, ou muito maior que o original."""
        if not any(c.isalpha() for c in saida) and any(c.isalpha() for c in entrada):
            return True
        fator = 6 if IDIOMAS[self.idioma_origem][2] else 4
        return len(saida) > fator * len(entrada) + 20

    def traduzir(self, textos: list[str]) -> list[str]:
        self.falhou = False
        faltam = [t for t in dict.fromkeys(textos) if self._k(t) not in self.cache]
        lotes, atual = [], []
        for t in faltam:
            if atual and len("\n".join(atual + [t])) > self.MAX_CHARS:
                lotes.append(atual)
                atual = []
            atual.append(t)
        if atual:
            lotes.append(atual)
        novos = 0
        for lote in lotes:
            partes = None
            try:
                partes = [p.strip() for p in self._pedido("\n".join(lote), lote=True).split("\n")]
                partes = [p for p in partes if p]
            except Intraduzivel:
                partes = None                     # alguma fala do lote: vê uma a uma
            except Exception as e:
                log(f"[!] Falha ao traduzir: {e}")
            if partes is not None and len(partes) == len(lote) and len(lote) > 1:
                # lote veio com o número certo de linhas, mas alguma pode ter
                # 'escorregado' (tradução de uma fala colada na outra): refaz só ela
                for j, (t, p) in enumerate(zip(lote, partes)):
                    if self._suspeita(t, p):
                        try:
                            partes[j] = self._pedido(t).replace("\n", " ").strip()
                        except Intraduzivel:
                            partes[j] = INTRADUZIVEL
                        except Exception:
                            pass
            if partes is None or len(partes) != len(lote):
                # o lote falhou ou veio bagunçado: um por um (cada um vale sozinho)
                partes = []
                for t in lote:
                    try:
                        partes.append(self._pedido(t).replace("\n", " ").strip())
                    except Intraduzivel:
                        partes.append(INTRADUZIVEL)
                    except Exception as e:
                        log(f"[!] Falha ao traduzir '{t[:25]}': {e}")
                        partes.append("")
            for k, tr in zip(lote, partes):
                if tr:
                    with _TRAVA_TRAD:
                        self.cache[self._k(k)] = tr
                    novos += 1
                else:
                    self.falhou = True
        if novos:
            _gravar_cache_traducao(forcar=False)
        return [("" if self.cache.get(self._k(t), "") == INTRADUZIVEL
                 else self.cache.get(self._k(t), "")) for t in textos]


def montar_original(grupo: Grupo, idioma: str) -> str:
    """Junta as linhas do balão na ordem de leitura."""
    linhas = list(grupo.linhas)
    if grupo.vertical:                    # colunas da direita para a esquerda
        linhas.sort(key=lambda l: (-l.x2, l.y1))
    else:
        linhas.sort(key=lambda l: (l.y1 + l.y2) / 2)
        # linhas na mesma altura: da esquerda para a direita
        ordenadas, i = [], 0
        while i < len(linhas):
            mesma = [linhas[i]]
            while (i + 1 < len(linhas) and abs(linhas[i + 1].centro[1] - mesma[0].centro[1])
                   < 0.5 * mesma[0].altura):
                i += 1
                mesma.append(linhas[i])
            ordenadas += sorted(mesma, key=lambda l: l.x1)
            i += 1
        linhas = ordenadas
    sep = IDIOMAS[idioma][3]
    texto = ""
    for l in linhas:
        t = l.texto.strip()
        if not texto:
            texto = t
        elif texto.endswith("-") and t[:1].isalpha():
            texto += t                    # palavra quebrada com hífen
        else:
            texto += sep + t
    texto = " ".join(texto.split()) if sep else texto
    texto = limpar_ocr(texto, idioma)
    if idioma == "en" and _e_maiusculo(texto):
        texto = caixa_de_frase(texto)     # tradutor erra menos sem CAPS LOCK
    return texto


def _e_maiusculo(t: str) -> bool:
    letras = [c for c in t if c.isalpha()]
    return len(letras) >= 2 and sum(c.isupper() for c in letras) / len(letras) > 0.8


def caixa_de_frase(t: str) -> str:
    t = t.lower()
    t = re.sub(r"(^|[.!?]\s+)([a-zà-ÿ])", lambda m: m.group(1) + m.group(2).upper(), t)
    t = re.sub(r"\bi\b", "I", t)
    t = re.sub(r"\bi'", "I'", t)
    return t


def vale_traduzir(texto: str) -> bool:
    # 'ー'/'〜' (prolongamento) e afins sozinhos não são fala
    letras = [c for c in texto if c.isalpha() and c not in "ーｰ〜～ッっ"]
    return len(letras) >= 1 and not re.fullmatch(r"[\W\d_]*[A-Za-z]?[\W\d_]*", texto)


# --------------------------------------------------------------------------
# Onomatopeias (SFX): o tradutor automático erra muito ('쾅' -> 'Kwang',
# 'ドキドキ' -> 'Doki doki'). Dicionário: (português, inglês, espanhol).
# Uma unidade só; repetições ('두근두근', 'ドンドン') são montadas sozinhas.
# --------------------------------------------------------------------------

_SFX_KO = {
    "쾅": ("BUM", "BOOM", "BUM"), "꽝": ("BUM", "BOOM", "BUM"), "콰앙": ("BUM", "BOOM", "BUM"),
    "콰광": ("KABUM", "KABOOM", "KABUM"), "펑": ("BUM", "BOOM", "BUM"),
    "쿵": ("TUM", "THUD", "PUM"), "쿠궁": ("RUMMM", "RUMBLE", "RUMMM"),
    "쿠구궁": ("RUMMM", "RUMBLE", "RUMMM"), "우르르": ("RUMMM", "RUMBLE", "RUMMM"),
    "퍽": ("PAF", "WHAM", "PAF"), "퍼억": ("PAF", "WHAM", "PAF"), "팍": ("PÁ", "WHAM", "PAF"),
    "빡": ("PÁ", "WHACK", "PAF"), "탁": ("TAC", "TAP", "TAC"), "툭": ("TUC", "TAP", "TOC"),
    "짝": ("PÁ", "SLAP", "ZAS"), "찰싹": ("PLAFT", "SLAP", "ZAS"),
    "휙": ("VUSH", "WHOOSH", "ZAS"), "휘익": ("VUSH", "WHOOSH", "ZAS"),
    "슉": ("VUSH", "SWISH", "ZAS"), "쉭": ("VUSH", "SWISH", "ZAS"), "쓱": ("SHUP", "SWISH", "ZAS"),
    "두근": ("TUM", "BA-DUM", "PUM"), "철컥": ("CLIC", "CLICK", "CLIC"),
    "딸깍": ("CLIC", "CLICK", "CLIC"), "찰칵": ("CLIC", "CLICK", "CLIC"),
    "똑": ("TOC", "KNOCK", "TOC"), "쨍그랑": ("CRASH", "CRASH", "CRASH"),
    "와장창": ("CRASH", "CRASH", "CRASH"), "꿀꺽": ("GLUP", "GULP", "GLUP"),
    "헉": ("HÃ!", "GASP", "¡AH!"), "흠": ("HUM", "HMM", "HUM"), "흑": ("SNIF", "SOB", "SNIF"),
    "훌쩍": ("SNIF", "SNIFF", "SNIF"), "쪽": ("SMACK", "SMOOCH", "MUAC"),
    "번쩍": ("FLASH", "FLASH", "FLASH"), "반짝": ("BRILHO", "SPARKLE", "BRILLO"),
    "끼익": ("IIIC", "SCREECH", "CHIRRIDO"), "부웅": ("VRUM", "VROOM", "BRUM"),
    "따르릉": ("TRIM", "RING", "RIIING"), "띵동": ("DING DONG", "DING DONG", "DING DONG"),
    "뚜벅": ("TAP", "STEP", "TAP"), "터벅": ("TAP", "STEP", "TAP"), "저벅": ("TAP", "STEP", "TAP"),
    "쿨쿨": ("ZZZ", "ZZZ", "ZZZ"), "드르렁": ("ZZZ", "SNORE", "ZZZ"),
    "덜덜": ("TREME", "SHIVER", "TIEMBLA"), "부들": ("TREME", "TREMBLE", "TIEMBLA"),
    "움찔": ("SUSTO", "FLINCH", "SOBRESALTO"), "멈칫": ("PARA", "FREEZE", "SE DETIENE"),
    "끄덕": ("ACENA", "NOD", "ASIENTE"), "빤히": ("ENCARA", "STARE", "MIRADA"),
    "씨익": ("SORRISINHO", "SMIRK", "SONRISA"), "방긋": ("SORRISO", "SMILE", "SONRISA"),
    "꽉": ("APERTA", "SQUEEZE", "APRIETA"), "덥석": ("AGARRA", "GRAB", "AGARRA"),
    "쏴아": ("SHAAA", "SPLASH", "SHAAA"), "첨벙": ("SPLASH", "SPLASH", "SPLASH"),
    "콜록": ("COF", "COUGH", "COF"), "에취": ("ATCHIM", "ACHOO", "ACHÍS"),
    "꼬르륵": ("RONC", "GROWL", "GRRR"), "부스럭": ("CRESC", "RUSTLE", "CRUJE"),
    "와": ("UAU", "WOW", "GUAU"), "엥": ("HÃ", "HUH", "EH"),
}
_SFX_JA = {   # chaves em katakana, sem ッ/ー (normalizado antes da busca)
    "ドン": ("BUM", "BOOM", "BUM"), "ドカン": ("KABUM", "KABOOM", "KABUM"),
    "ドカ": ("POW", "POW", "PAF"), "バン": ("BAM", "BANG", "BAM"), "ガン": ("BAM", "BANG", "BAM"),
    "ゴン": ("POC", "BONK", "POC"), "ゴ": ("POC", "BONK", "POC"), "ドキ": ("TUM", "BA-DUM", "PUM"),
    "ドクン": ("TUM", "BA-DUMP", "PUM"), "バキ": ("CRACK", "CRACK", "CRAC"),
    "ボキ": ("CRACK", "CRACK", "CRAC"), "メキ": ("CREC", "CREAK", "CREC"),
    "ガシャン": ("CRASH", "CRASH", "CRASH"), "ガシャ": ("CRASH", "CRASH", "CRASH"),
    "ガタ": ("TREC", "RATTLE", "TRAC"), "パン": ("PÁ", "SLAP", "PAF"),
    "パチ": ("PLAC", "SNAP", "PLAC"), "バタ": ("PLAFT", "THUD", "PLAF"), "ドサ": ("TUM", "THUD", "PUM"),
    "ス": ("SUSH", "SWISH", "ZAS"), "シュ": ("VUSH", "WHOOSH", "ZAS"),
    "ヒュ": ("FIUUU", "WHOOSH", "FIUUU"), "ズバ": ("ZÁS", "SLASH", "ZAS"),
    "ザシュ": ("ZÁS", "SLASH", "ZAS"), "ピカ": ("FLASH", "FLASH", "DESTELLO"),
    "キラ": ("BRILHO", "SPARKLE", "BRILLO"), "ブル": ("TREME", "SHIVER", "TIEMBLA"),
    "ゾク": ("ARREPIO", "SHIVER", "ESCALOFRÍO"), "イラ": ("GRR", "GRR", "GRR"),
    "ムカ": ("GRR", "GRR", "GRR"), "ズキ": ("LATEJA", "THROB", "PUNZADA"),
    "ジ": ("ENCARA", "STARE", "MIRADA"), "ジロ": ("ENCARA", "GLARE", "MIRADA"),
    "ニコ": ("SORRISO", "SMILE", "SONRISA"), "ニヤ": ("SORRISINHO", "SMIRK", "SONRISA"),
    "ギュ": ("APERTA", "SQUEEZE", "APRIETA"), "ガシ": ("AGARRA", "GRAB", "AGARRA"),
    "ビク": ("SUSTO", "FLINCH", "SOBRESALTO"), "ハ": ("HÃ!", "GASP", "¡AH!"),
    "ゴク": ("GLUP", "GULP", "GLUP"), "ゴクリ": ("GLUP", "GULP", "GLUP"),
    "ペコ": ("REVERÊNCIA", "BOW", "REVERENCIA"), "コク": ("ACENA", "NOD", "ASIENTE"),
    "シン": ("SILÊNCIO", "SILENCE", "SILENCIO"), "ポン": ("TAP", "PAT", "TAP"),
    "トン": ("TOC", "TAP", "TOC"), "コン": ("TOC", "KNOCK", "TOC"),
    "カチ": ("CLIC", "CLICK", "CLIC"), "カチャ": ("CLIC", "CLICK", "CLIC"),
    "ピンポン": ("DING DONG", "DING DONG", "DING DONG"), "チュ": ("SMACK", "SMOOCH", "MUAC"),
    "グ": ("RONC", "GROWL", "GRRR"), "ゴロ": ("TRUUM", "RUMBLE", "TRUUM"),
    "ザザ": ("SHAAA", "SPLASH", "SHAAA"), "ボ": ("FUUU", "FWOOSH", "FUUU"),
    "ゴゴゴ": ("", "", ""),           # 'aura ameaçadora': fica como no original
}
_SFX_ZH = {
    "轰": ("BUM", "BOOM", "BUM"), "轟": ("BUM", "BOOM", "BUM"), "砰": ("PÁ", "BANG", "PUM"),
    "嘭": ("PUM", "BANG", "PUM"), "咚": ("TUM", "THUD", "PUM"), "啪": ("PÁ", "SLAP", "ZAS"),
    "咔": ("CLIC", "CLICK", "CLIC"), "咔嚓": ("CRACK", "CRACK", "CRAC"),
    "喀嚓": ("CRACK", "CRACK", "CRAC"), "嗖": ("VUSH", "WHOOSH", "ZAS"),
    "唰": ("VUSH", "SWISH", "ZAS"), "噗": ("PUF", "PFFT", "PUF"), "哗": ("SHAAA", "SPLASH", "SHAAA"),
    "嘩": ("SHAAA", "SPLASH", "SHAAA"), "咕噜": ("GLUP", "GULP", "GLUP"),
    "咕嘟": ("GLUP", "GULP", "GLUP"), "扑通": ("TUM", "THUMP", "PUM"),
    "噗通": ("TUM", "THUMP", "PUM"), "怦": ("TUM", "BA-DUM", "PUM"),
    "嘀嗒": ("TIC-TAC", "TICK-TOCK", "TIC-TAC"), "叮": ("DING", "DING", "DING"),
    "叮咚": ("DING DONG", "DING DONG", "DING DONG"), "呜": ("BUÁ", "SOB", "BUA"),
    "嗚": ("BUÁ", "SOB", "BUA"), "哼": ("HMPF", "HMPH", "HMPF"), "嗯": ("HUM", "HMM", "MMM"),
    "哇": ("UAU", "WOW", "GUAU"), "咳": ("COF", "COUGH", "COF"), "嘶": ("SSS", "HISS", "SSS"),
    "呼": ("UFA", "PHEW", "UF"), "啧": ("TSC", "TSK", "TSK"), "嘖": ("TSC", "TSK", "TSK"),
}
_SFX_EN = {
    "boom": ("BUM", "", "BUM"), "bam": ("BAM", "", "BAM"), "bang": ("BANG", "", "BANG"),
    "crash": ("CRASH", "", "CRASH"), "thud": ("TUM", "", "PUM"), "whoosh": ("VUSH", "", "ZAS"),
    "slam": ("BLAM", "", "PLAM"), "knock": ("TOC", "", "TOC"), "click": ("CLIC", "", "CLIC"),
    "gasp": ("ARFA", "", "JADEO"), "sigh": ("SUSPIRO", "", "SUSPIRO"), "gulp": ("GLUP", "", "GLUP"),
    "sniff": ("SNIF", "", "SNIF"), "crack": ("CRACK", "", "CRAC"), "thump": ("TUM", "", "PUM"),
    "ba-dump": ("TUM-TUM", "", "PUM-PUM"), "slash": ("ZÁS", "", "ZAS"), "grab": ("AGARRA", "", "AGARRA"),
    "stare": ("ENCARA", "", "MIRADA"), "nod": ("ACENA", "", "ASIENTE"), "shiver": ("TREME", "", "TIEMBLA"),
    "cough": ("COF", "", "COF"), "growl": ("GRRR", "", "GRRR"), "smirk": ("SORRISINHO", "", "SONRISA"),
}
_SFX = {"ko": _SFX_KO, "ja": _SFX_JA, "zh": _SFX_ZH, "zh-tw": _SFX_ZH, "en": _SFX_EN}
_RISO = {"ko": "ㅋㅎ하히흐헤호크키큭킥", "ja": "ハヒフヘホ", "zh": "哈嘿呵嘻", "zh-tw": "哈嘿呵嘻"}
_RISO_SAIDA = {"pt": "HAHAHA", "en": "HAHAHA", "es": "JAJAJA"}


def _normalizar_sfx(texto: str, idioma: str) -> str:
    t = re.sub(r"[\s!?！？.…。・~〜～♪♡♥★☆、,\-—ー]+", "", texto)
    if idioma == "ja":
        t = "".join(chr(ord(c) + 0x60) if "ぁ" <= c <= "ゖ" else c for c in t)
        t = t.replace("ッ", "").replace("ｯ", "")
    elif idioma == "en":
        t = t.lower()
    return t


def traduzir_sfx(texto: str, idioma: str, destino: str) -> str | None:
    """Tradução de onomatopeia pelo dicionário, ou None se não for uma.
    Rápido (só busca em dicionário)."""
    tabela = _SFX.get(idioma)
    if not tabela:
        return None
    t = _normalizar_sfx(texto, idioma)
    if not t or len(t) > 12:
        return None
    col = {"pt": 0, "en": 1, "es": 2}.get(destino.split("-")[0].lower(), 1)
    if idioma == "en" and col == 1:
        return None                        # inglês -> inglês: nada a fazer
    exclama = ("?" if re.search(r"[?？]", texto) else "") + \
              ("!" if re.search(r"[!！]", texto) else "")
    riso = _RISO.get(idioma)
    if riso and len(t) >= 2 and all(c in riso for c in t):
        return _RISO_SAIDA.get(destino.split("-")[0].lower(), "HAHAHA") + exclama

    def pegar(chave):
        v = tabela.get(chave)
        return None if v is None else (v[col] or v[0])   # "" = manter original

    s = pegar(t)
    if s is None:
        # repetição de uma unidade: 두근두근, ドンドン, 咚咚咚
        for n in range(1, min(4, len(t) // 2) + 1):
            u = t[:n]
            if len(t) % n == 0 and u * (len(t) // n) == t:
                # 'ゴゴゴゴ' é a entrada 'ゴゴゴ' esticada, não 'ゴ' x4
                for k in (3, 2):
                    if tabela.get(u * k) is not None:
                        v = pegar(u * k)
                        return (v + exclama) if v and exclama else v
                base = pegar(u)
                if base is not None:
                    s = "" if not base else "-".join([base] * min(3, len(t) // n))
                    break
    if s is None:
        return None
    if s == "":
        return ""                          # conhecida, mas fica a original
    if exclama and not s.endswith(("!", "?")):
        s += exclama
    return s


def parece_frase(texto: str, idioma: str) -> bool:
    """Texto sobre a arte que vale traduzir (placa, legenda, pensamento) em
    vez de onomatopeia curta."""
    esperadas = IDIOMAS[idioma][2]
    if esperadas:
        n = len(re.findall(f"[{esperadas}]", texto))
        if n < 5:
            return False
        t = _normalizar_sfx(texto, idioma)
        # repetição tipo ゴゴゴゴゴ / 쿵쿵쿵쿵 não é frase
        return len(set(t)) > max(2, len(t) // 3)
    palavras = re.findall(f"[{LATINO}]+", texto)
    return len(palavras) >= 2 and sum(len(p) for p in palavras) >= 6


def ordem_de_leitura(grupos: list[Grupo], idioma: str) -> list[Grupo]:
    """Ordem em que as falas são lidas (o tradutor usa as vizinhas como
    contexto). Mangá japonês: na mesma faixa, da direita para a esquerda."""
    gs = sorted(grupos, key=lambda g: (g.caixa[1], g.caixa[0]))
    if idioma != "ja" or len(gs) < 2:
        return gs
    filas: list[list[Grupo]] = []
    for g in gs:
        y1, y2 = g.caixa[1], g.caixa[3]
        if filas:
            f = filas[-1]
            fy1, fy2 = min(h.caixa[1] for h in f), max(h.caixa[3] for h in f)
            sob = min(y2, fy2) - max(y1, fy1)
            if sob > 0.5 * min(y2 - y1, fy2 - fy1):
                f.append(g)
                continue
        filas.append([g])
    return [g for f in filas for g in sorted(f, key=lambda h: -h.caixa[2])]


def limpar_ocr(texto: str, idioma: str) -> str:
    """Tira lixo típico do OCR antes de traduzir (o tradutor se confunde)."""
    t = texto
    esperadas = IDIOMAS[idioma][2]
    if idioma == "en":
        t = re.sub(r"(?<![A-Za-z])\|(?![A-Za-z])", "I", t)     # '| THINK' -> 'I THINK'
    t = re.sub(r"[|_]+", " " if IDIOMAS[idioma][3] else "", t)
    if esperadas:
        # letra latina solta no meio de coreano/japonês/chinês = lixo
        t = re.sub(f"(?<=[{esperadas}])\\s*[A-Za-z]\\s*(?=[{esperadas}])",
                   IDIOMAS[idioma][3], t)
    t = re.sub(r"(\D)\1{3,}", r"\1\1\1", t)                # ㅋㅋㅋㅋㅋㅋ -> ㅋㅋㅋ (número fica)
    t = re.sub(r"([~〜～])[~〜～]+", r"\1", t)
    return " ".join(t.split()) if IDIOMAS[idioma][3] else t.strip()


def arrumar_traducao(t: str, original: str, estilo: str, origem_maiuscula: bool) -> str:
    t = " ".join(t.replace("\n", " ").split())
    t = re.sub(r"\s+([,.!?;:…%])", r"\1", t)           # "olá !" -> "olá!"
    t = re.sub(r"(^|\s)([¿¡(\"“])\s+", r"\1\2", t)      # só após ABRIR
    t = re.sub(r"\s+([)”»])", r"\1", t)
    t = re.sub(r"\.{4,}", "...", t)
    t = re.sub(r"([!?])\1{3,}", r"\1\1\1", t)
    if not re.search(r"[\"“”「『]", original) and len(t) > 1 and \
            t[0] in "\"“" and t[-1] in "\"”":
        t = t[1:-1].strip()                              # aspas que o tradutor inventou
    if estilo == "maiusculas" or (estilo == "auto" and origem_maiuscula):
        t = t.upper()
    return t.strip()


# ==========================================================================
# Análise da imagem: fundo, balões e agrupamento
# ==========================================================================

def _janela(caixa, mx, my, W, H):
    x1, y1, x2, y2 = caixa
    return max(0, int(x1 - mx)), max(0, int(y1 - my)), min(W, int(x2 + mx)), min(H, int(y2 + my))


def dist_cor(jan: np.ndarray, cor) -> np.ndarray:
    """Maior diferença por canal entre cada pixel e uma cor (int16).
    Canal a canal com np.maximum: ~4x mais rápido que .max(axis=2)."""
    c = [int(v) for v in cor]
    d = np.abs(jan[..., 0].astype(np.int16) - c[0])
    np.maximum(d, np.abs(jan[..., 1].astype(np.int16) - c[1]), out=d)
    np.maximum(d, np.abs(jan[..., 2].astype(np.int16) - c[2]), out=d)
    return d


def mascara_retangulos(linhas, x0, y0, x1, y1, m: int = 0) -> np.ndarray:
    mk = np.zeros((y1 - y0, x1 - x0), bool)
    for l in linhas:
        a, b = max(0, l.x1 - m - x0), max(0, l.y1 - m - y0)
        c, d = min(x1 - x0, l.x2 + m - x0), min(y1 - y0, l.y2 + m - y0)
        if a < c and b < d:
            mk[b:d, a:c] = True
    return mk


def analisar_fundo(img: np.ndarray, linha: Linha, todas: list[Linha]):
    """Olha um anel em volta da linha (sem contar outros textos).
    Devolve (liso?, cor do fundo). Se o anel normal pegar a borda de um
    balão apertado, tenta um anel mais fino antes de desistir."""
    liso, cor = _anel(img, linha, todas, max(4, linha.altura // 2))
    if not liso:
        liso2, cor2 = _anel(img, linha, todas, max(3, linha.altura // 5))
        if liso2:
            return liso2, cor2
    return liso, cor


def _anel(img: np.ndarray, linha: Linha, todas: list[Linha], e: int):
    H, W = img.shape[:2]
    x0, y0, x1, y1 = _janela((linha.x1, linha.y1, linha.x2, linha.y2), e, e, W, H)
    if x1 <= x0 or y1 <= y0:
        return False, (255, 255, 255)
    janela = img[y0:y1, x0:x1]
    textos = mascara_retangulos([l for l in todas if l.x2 > x0 and l.x1 < x1
                                 and l.y2 > y0 and l.y1 < y1], x0, y0, x1, y1, 1)
    px = janela[~textos]
    if len(px) < 20:
        px = janela.reshape(-1, 3)
    cor = np.median(px, axis=0)
    perto = (np.abs(px.astype(np.int16) - cor.astype(np.int16)).max(axis=1) < 40).mean()
    return bool(perto >= 0.78), tuple(int(c) for c in cor)


def _cor_parecida(a, b, tol=40) -> bool:
    return max(abs(int(x) - int(y)) for x, y in zip(a, b)) <= tol


def _ids_trechos(ok: np.ndarray) -> np.ndarray:
    """Numera os trechos contínuos de pixels 'ok' em cada linha (0 = fora)."""
    h, w = ok.shape
    inicio = ok.copy()
    inicio[:, 1:] &= ~ok[:, :-1]
    ids = np.cumsum(inicio.ravel()).reshape(h, w)
    ids[~ok] = 0
    return ids


def _caixa_mascara(m: np.ndarray):
    """(y0, y1, x0, x1) justos de uma máscara, ou None se vazia."""
    lin = np.flatnonzero(m.any(axis=1))
    if len(lin) == 0:
        return None
    col = np.flatnonzero(m.any(axis=0))
    return int(lin[0]), int(lin[-1]) + 1, int(col[0]), int(col[-1]) + 1


def _rotulos(m: np.ndarray):
    """(n, rótulos) dos componentes 4-conectados, em C (OpenCV ou SciPy).
    None se nenhum dos dois estiver instalado (aí usa o laço em numpy)."""
    if cv2 is not None:
        return cv2.connectedComponents(np.ascontiguousarray(m).view(np.uint8), connectivity=4)
    if ndi is not None:
        rot, n = ndi.label(m)             # estrutura padrão = 4-vizinhos
        return n + 1, rot
    return None


def propagar(ok: np.ndarray, sementes: np.ndarray, max_iter: int = 200) -> np.ndarray:
    """Preenchimento (4-vizinhos) vetorizado: alterna linhas e colunas
    marcando trechos inteiros tocados. Rápido mesmo sem OpenCV/scipy."""
    reg = sementes & ok
    if not reg.any():
        return reg
    cx = _caixa_mascara(ok)
    y0, y1, x0, x1 = cx
    if (y1 - y0) * (x1 - x0) < 0.7 * ok.size:
        # só a caixa onde existe 'ok' (fora dela nada se propaga): bem
        # mais rápido quando a máscara é pequena dentro de uma janela grande
        out = np.zeros_like(reg)
        out[y0:y1, x0:x1] = propagar(ok[y0:y1, x0:x1], reg[y0:y1, x0:x1], max_iter)
        return out
    r = _rotulos(ok) if ok.size > 4096 else None
    if r is not None:
        # componentes conectados em C (exato)
        n, rot = r
        tocados = np.zeros(int(n), bool)
        tocados[rot[reg]] = True
        tocados[0] = False
        return tocados[rot]
    ids_l = _ids_trechos(ok)
    ids_c = _ids_trechos(ok.T).T
    nl, nc = ids_l.max() + 1, ids_c.max() + 1
    anterior = -1
    for _ in range(max_iter):
        tocados = np.zeros(nl, bool)
        tocados[ids_l[reg]] = True
        tocados[0] = False
        reg = tocados[ids_l]
        tocados = np.zeros(nc, bool)
        tocados[ids_c[reg]] = True
        tocados[0] = False
        reg = tocados[ids_c]
        total = int(reg.sum())
        if total == anterior:
            break
        anterior = total
    return reg


def estrutura(tinta: np.ndarray, perto_do_texto: np.ndarray) -> np.ndarray:
    """Traços ligados a algo FORA da área do texto (borda do balão, desenho).
    Letras são manchas pequenas que não saem de perto do texto.
    Só precisa calcular dentro da caixa de 'perto' (+1 px): fora dela toda
    tinta já é semente, e um caminho que sai de 'perto' sai pela beirada."""
    H, W = tinta.shape
    out = tinta.copy()
    # textos longe uns dos outros (outros balões na mesma janela) são
    # calculados separados: cada conta fica do tamanho do próprio texto
    for cy0, cy1, cx0, cx1 in _cortes_xy(perto_do_texto):
        y0, y1, x0, x1 = max(0, cy0 - 1), min(H, cy1 + 1), max(0, cx0 - 1), min(W, cx1 + 1)
        t, p = tinta[y0:y1, x0:x1], perto_do_texto[y0:y1, x0:x1]
        out[y0:y1, x0:x1] = propagar(t, t & ~p)
    return out


def _cortes_xy(m: np.ndarray, vao: int = 2) -> list[tuple[int, int, int, int]]:
    """Caixas (y0, y1, x0, x1) da máscara separadas por faixas vazias de
    pelo menos 'vao' linhas/colunas (corte XY recursivo). As caixas +1 px
    não se tocam, então dá para processar cada uma sozinha."""
    cx = _caixa_mascara(m)
    if cx is None:
        return []
    pilha, saida = [cx], []
    while pilha:
        y0, y1, x0, x1 = pilha.pop()
        sub = m[y0:y1, x0:x1]
        partiu = False
        for eixo in (1, 0):                       # linhas vazias, depois colunas
            cheio = sub.any(axis=eixo)
            idx = np.flatnonzero(cheio)
            saltos = np.flatnonzero(np.diff(idx) > vao)
            if len(saltos) == 0:
                continue
            inicios = np.concatenate([[idx[0]], idx[saltos + 1]])
            fins = np.concatenate([idx[saltos] + 1, [idx[-1] + 1]])
            for a, b in zip(inicios, fins):
                if eixo == 1:
                    pedaco = (y0 + int(a), y0 + int(b), x0, x1)
                else:
                    pedaco = (y0, y1, x0 + int(a), x0 + int(b))
                c2 = _caixa_mascara(m[pedaco[0]:pedaco[1], pedaco[2]:pedaco[3]])
                if c2 is not None:
                    pilha.append((pedaco[0] + c2[0], pedaco[0] + c2[1],
                                  pedaco[2] + c2[2], pedaco[2] + c2[3]))
            partiu = True
            break
        if not partiu:
            saida.append((y0, y1, x0, x1))
    return saida


VAZOU = "vazou"          # inundar(so_fechada=True): a região chega na beirada


def inundar(img, x0, y0, x1, y1, sementes, cor, passaveis, tol=48, dist=None,
            so_fechada=False):
    """Balde de tinta: a partir das sementes, pinta tudo da cor do fundo
    (atravessando as letras, mas nunca a borda do balão).
    dist: distância de cor já calculada para esta janela (reaproveitada
    entre as tolerâncias de detectar_balao).
    so_fechada: quem chama só quer região fechada; se vazar até a beirada
    da janela devolve VAZOU sem terminar a conta (bem mais rápido)."""
    if dist is None:
        dist = dist_cor(img[y0:y1, x0:x1], cor)
    ok = dist <= tol
    passaveis = [l for l in passaveis if l.x2 > x0 and l.x1 < x1 and l.y2 > y0 and l.y1 < y1]
    rect = mascara_retangulos(passaveis, x0, y0, x1, y1)
    if rect.any():
        perto = _perto_dos_textos(passaveis, x0, y0, x1, y1)
        rect &= ~estrutura(~ok, perto)
    ok |= rect
    sem = np.zeros_like(ok)
    for sx, sy in sementes:
        px, py = int(sx - x0), int(sy - y0)
        if 0 <= px < x1 - x0 and 0 <= py < y1 - y0:
            sem[py, px] = True
    if not (sem & ok).any():
        return None
    if so_fechada and ok.size > 150_000:
        # 1º em meia resolução (bloco 2x2 só passa se os 4 pixels passam):
        # tudo que a versão pequena alcança a grande também alcança. Se a
        # pequena já vaza até a beirada, a grande também: devolve logo.
        h2, w2 = ok.shape[0] // 2 * 2, ok.shape[1] // 2 * 2
        o = ok[:h2, :w2]
        ok2 = o[0::2, 0::2] & o[1::2, 0::2] & o[0::2, 1::2] & o[1::2, 1::2]
        s = sem[:h2, :w2]
        sem2 = (s[0::2, 0::2] | s[1::2, 0::2] | s[0::2, 1::2] | s[1::2, 1::2]) & ok2
        if sem2.any():
            r2 = propagar(ok2, sem2)
            if toca_borda(r2):
                return VAZOU
            grande = np.zeros_like(ok)
            grande[:h2, :w2] = np.repeat(np.repeat(r2, 2, 0), 2, 1)
            sem = sem | grande            # semente densa: converge em 1-2 voltas
    return propagar(ok, sem)


def _perto_dos_textos(linhas, x0, y0, x1, y1) -> np.ndarray:
    m = np.zeros((y1 - y0, x1 - x0), bool)
    for l in linhas:
        e = int(l.altura * 0.45) + 3
        a, b = max(0, l.x1 - e - x0), max(0, l.y1 - e - y0)
        c, d = min(x1 - x0, l.x2 + e - x0), min(y1 - y0, l.y2 + e - y0)
        if a < c and b < d:
            m[b:d, a:c] = True
    return m


def preencher_buracos(reg: np.ndarray) -> np.ndarray:
    """Região + tudo que ela cerca. Fora da caixa da região não há furo:
    a conta é feita só dentro dela (bem menor que a janela)."""
    cx = _caixa_mascara(reg)
    if cx is None:
        return reg.copy()
    y0, y1, x0, x1 = cx
    if (y1 - y0) * (x1 - x0) < 0.8 * reg.size:
        out = np.zeros_like(reg)
        out[y0:y1, x0:x1] = preencher_buracos(reg[y0:y1, x0:x1])
        return out
    comp = np.pad(~reg, 1, constant_values=True)
    borda = np.zeros_like(comp)
    borda[0, :] = borda[-1, :] = True
    borda[:, 0] = borda[:, -1] = True
    fora = propagar(comp, borda)[1:-1, 1:-1]
    return ~fora


_CRUZ = None


def dilatar(m: np.ndarray, r: int = 1) -> np.ndarray:
    """Dilatação em cruz (4-vizinhos), r vezes."""
    global _CRUZ
    if r <= 0:
        return m.copy()
    if cv2 is not None and m.size > 2048:
        if _CRUZ is None:
            _CRUZ = cv2.getStructuringElement(cv2.MORPH_CROSS, (3, 3))
        return cv2.dilate(np.ascontiguousarray(m).view(np.uint8), _CRUZ, iterations=r).view(bool)
    if ndi is not None and m.size > 2048:
        return ndi.binary_dilation(m, iterations=r)
    out = m.copy()
    for _ in range(r):
        o = out.copy()
        o[1:] |= out[:-1]; o[:-1] |= out[1:]
        o[:, 1:] |= out[:, :-1]; o[:, :-1] |= out[:, 1:]
        out = o
    return out


def tinta_do_texto(jan: np.ndarray, cor, retangulos: np.ndarray,
                   limite: np.ndarray, tol: int = 48) -> np.ndarray:
    """Varinha mágica: cada mancha de 'tinta' que encosta num retângulo de
    texto do OCR conta como letra (pega pedaços fora da caixa do OCR)."""
    tinta = dist_cor(jan, cor) > tol
    estr = estrutura(tinta, limite)
    letras = tinta & limite & ~estr
    sementes = letras & retangulos
    if not sementes.any():
        return sementes
    return propagar(letras, sementes)


def fechar_furinhos(area: np.ndarray) -> np.ndarray:
    """Tapa pixels isolados que quebrariam uma linha inteira de texto."""
    a = area.copy()
    a[1:-1] |= area[:-2] & area[2:]
    a[:, 1:-1] |= area[:, :-2] & area[:, 2:]
    return a


def toca_borda(reg: np.ndarray) -> bool:
    return bool(reg[0].any() or reg[-1].any() or reg[:, 0].any() or reg[:, -1].any())


def detectar_balao(img, linha: Linha, passaveis, cor) -> Regiao | None:
    """Tenta achar o balão fechado que contém a linha."""
    H, W = img.shape[:2]
    h = linha.altura
    cx, cy = linha.centro
    # tolerâncias decrescentes: balão branco SEM contorno em fundo quase
    # branco só se separa do fundo com tolerância baixa
    caixa = (linha.x1, linha.y1, linha.x2, linha.y2)
    # distância de cor calculada uma vez, na maior janela, e recortada
    mg = int(min(max(6 * h, 70) * 3.0, 900))
    G = _janela(caixa, mg, mg, W, H)
    dist_g = dist_cor(img[G[1]:G[3], G[0]:G[2]], cor)
    for tol in (48, 22, 11):
        for fator in (1.0, 3.0):
            m = int(min(max(6 * h, 70) * fator, 900))
            x0, y0, x1, y1 = _janela(caixa, m, m, W, H)
            reg = inundar(img, x0, y0, x1, y1, [(cx, cy)], cor, passaveis, tol,
                          dist_g[y0 - G[1]:y1 - G[1], x0 - G[0]:x1 - G[0]], so_fechada=True)
            if reg is None:
                break
            if reg is not VAZOU and not toca_borda(reg):
                cheio = preencher_buracos(reg)
                # pequeno demais = pegou só o miolo entre letras: não serve
                if cheio.sum() < 1.3 * (linha.x2 - linha.x1) * (linha.y2 - linha.y1):
                    break
                perto = _perto_dos_textos([l for l in passaveis if l.x2 > x0 and l.x1 < x1
                                           and l.y2 > y0 and l.y1 < y1], x0, y0, x1, y1)
                if _furos_espalhados(cheio & ~reg & ~perto, cheio):
                    break                 # vazou p/ a retícula do quadro: tolerância menor
                return Regiao(x0, y0, cheio, reg, fechada=True)
    return None


def _furos_espalhados(furos: np.ndarray, cheio: np.ndarray, c: int = 16) -> bool:
    """Balão de verdade só tem 'furos' (tinta) nas letras; um quadro de
    retícula/textura tem pontinhos espalhados por todo lado. Desenho dentro
    do balão (carinha, coração) fica num canto: não conta."""
    cx = _caixa_mascara(cheio)
    if cx is None or furos.sum() < 0.02 * cheio.sum():
        return False
    y0, y1, x0, x1 = cx
    h, w = (y1 - y0) // c, (x1 - x0) // c
    if h < 4 or w < 4:
        return False
    f = furos[y0:y0 + h * c, x0:x0 + w * c].reshape(h, c, w, c).any(axis=(1, 3))
    dentro = cheio[y0:y0 + h * c, x0:x0 + w * c].reshape(h, c, w, c).all(axis=(1, 3))
    quadrantes = 0
    for fy in (slice(0, h // 2), slice(h // 2, h)):
        for fx in (slice(0, w // 2), slice(w // 2, w)):
            d = dentro[fy, fx]
            if d.sum() >= 3 and (f[fy, fx] & d).sum() > 0.3 * d.sum():
                quadrantes += 1
    return quadrantes >= 3


def _agrupar_proximas(linhas: list[Linha], folga: float = 1.0) -> list[list[Linha]]:
    n = len(linhas)
    pai = list(range(n))

    def raiz(i):
        while pai[i] != i:
            pai[i] = pai[pai[i]]
            i = pai[i]
        return i

    for i in range(n):
        a = linhas[i]
        for j in range(i + 1, n):
            b = linhas[j]
            ref = min(a.altura, b.altura)
            dx = max(0, max(a.x1, b.x1) - min(a.x2, b.x2))
            dy = max(0, max(a.y1, b.y1) - min(a.y2, b.y2))
            if a.vertical and b.vertical:
                junta = dx < 0.9 * ref * folga and dy < 0.6 * ref
            else:
                sob_x = min(a.x2, b.x2) - max(a.x1, b.x1)
                junta = (dy < 1.3 * ref * folga and dx == 0 and sob_x > -0.3 * ref
                         and abs(a.altura - b.altura) < 0.6 * max(a.altura, b.altura))
            if junta:
                pai[raiz(i)] = raiz(j)
    grupos: dict[int, list[Linha]] = {}
    for i, l in enumerate(linhas):
        grupos.setdefault(raiz(i), []).append(l)
    return list(grupos.values())


def _dividir_regiao(reg: Regiao, clusters: list[list[Linha]]) -> list[Regiao]:
    """Balões colados (formato de 8): cada texto fica com a parte mais perto."""
    h, w = reg.area.shape
    yy, xx = np.ogrid[0:h, 0:w]
    dists = []
    for cl in clusters:
        bx1 = min(l.x1 for l in cl) - reg.x0
        by1 = min(l.y1 for l in cl) - reg.y0
        bx2 = max(l.x2 for l in cl) - reg.x0
        by2 = max(l.y2 for l in cl) - reg.y0
        dx = np.maximum(np.maximum(bx1 - xx, 0), xx - bx2)
        dy = np.maximum(np.maximum(by1 - yy, 0), yy - by2)
        dists.append(dx.astype(np.float32) ** 2 + dy.astype(np.float32) ** 2)
    dono = np.argmin(np.stack(dists), axis=0)
    return [Regiao(reg.x0, reg.y0, reg.area & (dono == k),
                   None if reg.fundo is None else reg.fundo & (dono == k), True)
            for k in range(len(clusters))]


def agrupar(img: np.ndarray, linhas: list[Linha]) -> list[Grupo]:
    H, W = img.shape[:2]
    infos = [analisar_fundo(img, l, linhas) for l in linhas]
    dono = [-1] * len(linhas)
    regioes: list[Regiao] = []
    ordem = sorted(range(len(linhas)), key=lambda i: (linhas[i].y1, linhas[i].x1))
    for i in ordem:
        if dono[i] >= 0 or not infos[i][0]:
            continue
        cor = infos[i][1]
        passaveis = [linhas[j] for j in range(len(linhas))
                     if infos[j][0] and _cor_parecida(infos[j][1], cor)]
        reg = detectar_balao(img, linhas[i], passaveis, cor)
        if reg is None:
            continue
        membros = []
        for j in range(len(linhas)):
            if dono[j] >= 0 or not infos[j][0]:
                continue
            cx, cy = linhas[j].centro
            px, py = int(cx - reg.x0), int(cy - reg.y0)
            if 0 <= py < reg.area.shape[0] and 0 <= px < reg.area.shape[1] and reg.area[py, px]:
                membros.append(j)
        if i not in membros:
            continue
        # região gigante (fundo do quadro, não balão)? trata como texto solto
        bx = (min(linhas[j].x1 for j in membros), min(linhas[j].y1 for j in membros),
              max(linhas[j].x2 for j in membros), max(linhas[j].y2 for j in membros))
        area_txt = max(1, (bx[2] - bx[0]) * (bx[3] - bx[1]))
        if reg.area.sum() > max(40 * area_txt, 0.3 * W * min(H, 1.5 * W)):
            continue      # fundo de um quadro inteiro, não um balão
        rid = len(regioes)
        regioes.append(reg)
        for j in membros:
            dono[j] = rid

    grupos: list[Grupo] = []
    for rid, reg in enumerate(regioes):
        idx_m = [j for j in range(len(linhas)) if dono[j] == rid]
        membros = [linhas[j] for j in idx_m]
        cor = infos[idx_m[0]][1]
        clusters = _agrupar_proximas(membros, folga=1.6)
        if len(clusters) == 1:
            grupos.append(Grupo(membros, "balao", cor, reg))
        else:
            for cl, sub in zip(clusters, _dividir_regiao(reg, clusters)):
                grupos.append(Grupo(cl, "balao", cor, sub))

    restantes = [j for j in range(len(linhas)) if dono[j] < 0]
    pos = {id(linhas[j]): j for j in restantes}
    for cl in _agrupar_proximas([linhas[j] for j in restantes]):
        idx = [pos[id(l)] for l in cl]
        lisos = [infos[j] for j in idx if infos[j][0]]
        if len(lisos) >= len(idx) / 2:
            g = Grupo(cl, "liso", lisos[0][1])
        else:
            g = Grupo(cl, "arte", infos[idx[0]][1])
        grupos.append(g)
    for g in grupos:
        if g.regiao is None:
            g.regiao = regiao_aberta(img, g)
        marcar_tinta(img, g)
    grupos.sort(key=lambda g: (g.caixa[1], g.caixa[0]))
    return grupos


def cor_do_texto(px: np.ndarray, fundo) -> tuple | None:
    """Cor predominante das letras originais (o que não é fundo)."""
    if len(px) < 10:
        return None
    dif = np.abs(px.astype(np.int16) - np.array(fundo, np.int16)).max(axis=1)
    letras = px[dif > 90]
    if len(letras) < max(8, 0.05 * len(px)):
        return None
    # onomatopeia colorida com contorno preto/branco: a mediana misturaria
    # as duas cores (sai um 'oliva'); usa só o preenchimento colorido
    l16 = letras.astype(np.int16)
    croma = l16.max(axis=1) - l16.min(axis=1)
    coloridas = letras[croma > 60]
    if len(coloridas) > 0.25 * len(letras):
        letras = coloridas
    return tuple(int(c) for c in np.median(letras, axis=0))


def _lum(c) -> float:
    return 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]


def marcar_tinta(img: np.ndarray, g: Grupo):
    """Acha as letras originais inteiras e libera esse espaço para o texto novo."""
    r = g.regiao
    hh, ww = r.area.shape
    x0, y0 = r.x0, r.y0
    rect = mascara_retangulos(g.linhas, x0, y0, x0 + ww, y0 + hh, 0)
    g.cor_texto = cor_do_texto(img[y0:y0 + hh, x0:x0 + ww][rect], g.cor)
    if g.tipo == "arte":
        g.tinta = tinta_sobre_arte(img[y0:y0 + hh, x0:x0 + ww], g, rect)
        return
    limite = _perto_dos_textos(g.linhas, x0, y0, x0 + ww, y0 + hh)
    jan = img[y0:y0 + hh, x0:x0 + ww]
    tinta = tinta_do_texto(jan, g.cor, rect, limite)
    tudo = dist_cor(jan, g.cor) > 48
    estr = estrutura(tudo, limite)
    # letras + serrilhado em volta; a borda do balão nunca é apagada
    g.tinta = dilatar(tinta, 1) & ~estr
    if r.fechada:
        # letra encostada na borda vira 'mordida' no interior do balão:
        # o fechamento morfológico tapa a mordida, mas não a curva da borda
        k = max(3, int(g.corpo * 0.5))
        fechado = ~dilatar(~dilatar(r.area, k), k)
        mordida = fechado & ~r.area & limite & tudo
        if mordida.any():
            g.tinta |= dilatar(mordida, 1) & fechado
    livre = rect & ~estr
    r.area = fechar_furinhos(r.area | g.tinta | livre)


def tinta_sobre_arte(jan: np.ndarray, g: Grupo, rect: np.ndarray) -> np.ndarray:
    """Só as letras (preenchimento + contorno) da onomatopeia/texto sobre o
    desenho, e não o retângulo inteiro: apagar o retângulo e reconstruir
    'come' a arte de trás (ainda mais sem OpenCV, no celular).
    None = não deu para isolar as letras (usa o retângulo justo)."""
    if g.cor_texto is None or not rect.any():
        return None
    k = max(2, int(g.corpo * 0.25))
    perto = dilatar(rect, k)
    a = jan.astype(np.int16)
    letra = (dist_cor(jan, g.cor_texto) < 70) & perto
    # só manchas que encostam na caixa do OCR (não pega desenho da mesma cor)
    letra = propagar(letra, letra & rect, max_iter=60)
    n_rect = int(rect.sum())
    if letra.sum() < 0.05 * n_rect:
        return None                       # não achou as letras
    # contorno da letra (preto ou branco) colado no preenchimento
    lum = a[..., 0] * 0.299 + a[..., 1] * 0.587 + a[..., 2] * 0.114
    # miolo branco/preto de letra grossa fica a até ~k px do contorno
    borda = dilatar(letra, max(2, k)) & perto & ((lum < 60) | (lum > 210))
    tinta = dilatar(letra | borda, 1) & perto
    if tinta.sum() > 0.9 * perto.sum():
        return None                       # pegou tudo: não é confiável
    return tinta


def regiao_aberta(img: np.ndarray, g: Grupo) -> Regiao:
    """Texto fora de balão: área em volta do texto original."""
    H, W = img.shape[:2]
    x1, y1, x2, y2 = g.caixa
    w, h = x2 - x1, y2 - y1
    a = g.altura_letra
    if g.vertical:                    # vira horizontal: precisa de mais largura
        mx = max((max(2.2 * w, 0.8 * h) - w) / 2, a)
        my = 0.1 * h
    else:
        mx = 0.12 * w + 0.6 * a
        my = 0.25 * h + 0.4 * a
    x0, y0, xa, ya = _janela((x1, y1, x2, y2), mx, my, W, H)
    area = np.ones((ya - y0, xa - x0), bool)
    fundo = None
    if g.tipo == "liso":
        fundo = inundar(img, x0, y0, xa, ya, [l.centro for l in g.linhas], g.cor, g.linhas)
        if fundo is not None:
            # só onde o fundo é liso (não escreve por cima do desenho)
            area = fundo | mascara_retangulos(g.linhas, x0, y0, xa, ya)
    return Regiao(x0, y0, area, fundo, False)


# ==========================================================================
# Limpeza do texto original
# ==========================================================================

def inpaint_simples(jan: np.ndarray, mascara: np.ndarray) -> np.ndarray:
    """Preenche a máscara puxando as cores de volta (sem OpenCV)."""
    def puxar(img, conhecido):
        h, w = conhecido.shape
        if conhecido.all() or not conhecido.any() or min(h, w) < 2:
            return img
        hh, ww = (h + 1) // 2 * 2, (w + 1) // 2 * 2
        ip = np.zeros((hh, ww, 3), np.float32)
        kp = np.zeros((hh, ww), np.float32)
        ip[:h, :w] = img * conhecido[..., None]
        kp[:h, :w] = conhecido
        s = ip.reshape(hh // 2, 2, ww // 2, 2, 3).sum(axis=(1, 3))
        c = kp.reshape(hh // 2, 2, ww // 2, 2).sum(axis=(1, 3))
        peq = s / np.maximum(c, 1e-6)[..., None]
        peq = puxar(peq, c > 0)
        grande = np.repeat(np.repeat(peq, 2, 0), 2, 1)[:h, :w]
        out = img.copy()
        out[~conhecido] = grande[~conhecido]
        return out

    img = jan.astype(np.float32)
    res = puxar(img, ~mascara)
    for _ in range(3):                # suaviza os blocos
        # borda repetida (np.roll dava a volta e puxava a cor do outro lado)
        p = np.pad(res, ((1, 1), (1, 1), (0, 0)), mode="edge")
        viz = (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:] + res) / 5
        res[mascara] = viz[mascara]
    return np.clip(res, 0, 255).astype(np.uint8)


def _periodo(faixa: np.ndarray, eixo: int, maximo: int = 40) -> tuple[int, float]:
    """Período de uma textura repetitiva (retícula) e quão forte ele é."""
    perfil = faixa.astype(np.float32).mean(axis=2) if faixa.ndim == 3 else faixa.astype(np.float32)
    # tira a tendência suave (degradê não é textura repetitiva)
    k = 9
    pad = np.pad(perfil, k // 2, mode="edge")
    cs = np.cumsum(np.cumsum(pad, 0), 1)
    cs = np.pad(cs, ((1, 0), (1, 0)))
    media = (cs[k:, k:] - cs[:-k, k:] - cs[k:, :-k] + cs[:-k, :-k]) / (k * k)
    perfil = perfil - media[:perfil.shape[0], :perfil.shape[1]]
    if perfil.std() < 5:
        return 0, 0.0
    perfil = perfil - perfil.mean()
    n = perfil.shape[eixo]
    melhor, forca = 0, 0.0
    base = (perfil ** 2).mean() + 1e-6
    if eixo == 1:
        perfil = perfil.T                 # sempre ao longo do 1º eixo (fatias, sem cópia)
    for p in range(2, min(maximo, n // 2)):
        c = float(np.einsum("ij,ij->", perfil[:n - p], perfil[p:]) / (perfil[:n - p].size * base))
        if c > forca:
            melhor, forca = p, c
    return melhor, forca


def copiar_textura(img: np.ndarray, x0, y0, x1, y1, mascara: np.ndarray) -> bool:
    """Fundo de retícula/padrão repetitivo: descobre o período (vertical e
    horizontal) numa faixa vizinha e 'ladrilha' o buraco mantendo a fase."""
    H, W = img.shape[:2]
    ys, xs = np.nonzero(mascara)
    if len(ys) == 0:
        return True
    by1, by2 = y0 + ys.min(), y0 + ys.max() + 1
    bx1, bx2 = x0 + xs.min(), x0 + xs.max() + 1
    faixas = []
    for d in (4, 10):                       # tenta colado e um pouco afastado
        faixas += [(by1 - d - 28, by1 - d, bx1, bx2), (by2 + d, by2 + d + 28, bx1, bx2),
                   (by1, by2, bx1 - d - 28, bx1 - d), (by1, by2, bx2 + d, bx2 + d + 28)]
    for fy1, fy2, fx1, fx2 in faixas:
        fy1, fy2, fx1, fx2 = max(0, fy1), min(H, fy2), max(0, fx1), min(W, fx2)
        if fy2 - fy1 < 12 or fx2 - fx1 < 12:
            continue
        faixa = img[fy1:fy2, fx1:fx2].astype(np.float32)
        if faixa.std() < 6:                 # liso: não é textura
            continue
        py, fy = _periodo(faixa, 0, maximo=(fy2 - fy1) // 2)
        px, fx = _periodo(faixa, 1, maximo=min(40, (fx2 - fx1) // 2))
        if py < 2 or px < 2 or min(fy, fx) < 0.45:
            continue
        # confere: ladrilhar a própria faixa a partir do canto reproduz ela?
        yy = (np.arange(fy2 - fy1) % py)[:, None]
        xx = (np.arange(fx2 - fx1) % px)[None, :]
        recon = faixa[yy, xx]
        if np.abs(recon - faixa).mean() > 22:
            continue
        gy = fy1 + (np.arange(by1, by2) - fy1) % py
        gx = fx1 + (np.arange(bx1, bx2) - fx1) % px
        m = mascara[by1 - y0:by2 - y0, bx1 - x0:bx2 - x0]
        destino = img[by1:by2, bx1:bx2]
        destino[m] = img[gy[:, None], gx[None, :]][m]
        return True
    return False


def reconstruir(img: np.ndarray, x0, y0, x1, y1, mascara: np.ndarray):
    if not mascara.any():
        return
    if copiar_textura(img, x0, y0, x1, y1, mascara):
        return
    # trabalha só no retângulo da máscara (+ margem): bem mais rápido no celular
    ys, xs = np.nonzero(mascara)
    mg = 12
    a0, b0 = max(0, xs.min() - mg), max(0, ys.min() - mg)
    a1, b1 = min(mascara.shape[1], xs.max() + 1 + mg), min(mascara.shape[0], ys.max() + 1 + mg)
    x0, y0, x1, y1 = x0 + a0, y0 + b0, x0 + a1, y0 + b1
    mascara = mascara[b0:b1, a0:a1]
    jan = np.ascontiguousarray(img[y0:y1, x0:x1])
    if cv2 is not None:
        img[y0:y1, x0:x1] = cv2.inpaint(jan, mascara.astype(np.uint8) * 255, 3,
                                        cv2.INPAINT_TELEA)
    else:
        img[y0:y1, x0:x1] = inpaint_simples(jan, mascara)


def _variacao_suave(jan: np.ndarray, mascara: np.ndarray) -> float:
    """Quanto a cor do fundo muda de um lado para outro (degradê), ignorando
    o ruído do JPEG: compara a mediana de cada ladrilho de uma grade 4x4."""
    h, w = mascara.shape
    medias = []
    for i in range(4):
        for j in range(4):
            sub = mascara[i * h // 4:(i + 1) * h // 4, j * w // 4:(j + 1) * w // 4]
            if sub.sum() >= 20:
                px = jan[i * h // 4:(i + 1) * h // 4, j * w // 4:(j + 1) * w // 4][sub]
                medias.append(np.median(px, axis=0))
    if len(medias) < 2:
        return 0.0
    m = np.array(medias, np.float32)
    return float((m.max(axis=0) - m.min(axis=0)).max())


def limpar_grupo(img: np.ndarray, g: Grupo):
    H, W = img.shape[:2]
    m = max(2, int(g.corpo) // 6)
    r = g.regiao
    hh, ww = r.area.shape
    x0, y0, x1, y1 = r.x0, r.y0, r.x0 + ww, r.y0 + hh
    if g.tipo == "arte":
        if g.tinta is not None and g.tinta.shape == (hh, ww):
            mask = g.tinta                # só as letras (máscara fina)
        else:                             # sem máscara fina: retângulo justo
            mask = mascara_retangulos(g.linhas, x0, y0, x1, y1, 2)
        reconstruir(img, x0, y0, x1, y1, mask)
        return
    apagar = g.tinta.copy() if g.tinta is not None else \
        mascara_retangulos(g.linhas, x0, y0, x1, y1, m)
    if r.fechada and r.fundo is not None:
        buracos = r.area & ~r.fundo & ~apagar
        area_txt = mascara_retangulos(g.linhas, x0, y0, x1, y1, 0).sum()
        longe = buracos & ~mascara_retangulos(g.linhas, x0, y0, x1, y1, int(g.corpo * 2.5))
        if buracos.sum() <= 2.5 * max(area_txt, 1) and longe.sum() <= 0.05 * max(area_txt, 1):
            # balão: tudo que está cercado pelo interior é texto (inclusive
            # linhas que o OCR não leu, pontuação, corações, furigana)
            apagar |= dilatar(buracos, 2) & r.area
        else:
            # muita tinta extra = provável desenho: só o que está perto do texto
            perto = mascara_retangulos(g.linhas, x0, y0, x1, y1, int(g.corpo * 0.7))
            apagar |= buracos & perto
    jan = img[y0:y1, x0:x1]
    liso = True
    if r.fundo is not None and r.fundo.any():
        amostra = jan[r.fundo & ~apagar]
        if len(amostra) > 30:
            desvio = np.abs(amostra.astype(np.int16) - np.median(amostra, axis=0)).max(axis=1)
            p90 = np.percentile(desvio, 90)
            # quase liso (vinheta/degradê leve): pintar chapado deixaria
            # mancha; reconstrói. Só chapa quando é liso de verdade.
            liso = p90 < 8 or (p90 < 30 and _variacao_suave(jan, r.fundo & ~apagar) < 7)
            # retícula clara (pontinhos espaçados) passa no p90, mas pintar
            # chapado apaga os pontos num retângulo visível: reconstrói
            if liso and not r.fechada:
                # o 'fundo' da inundação já exclui os pontos: mede numa
                # faixa em volta do texto, fora do que vai ser apagado
                faixa = mascara_retangulos(g.linhas, x0, y0, x1, y1, int(g.corpo * 0.8) + 4) \
                    & ~dilatar(apagar, 2)
                px = jan[faixa]
                if len(px) > 50:
                    dv = np.abs(px.astype(np.int16) - np.array(g.cor, np.int16)).max(axis=1)
                    if (dv > 35).mean() > 0.015:
                        liso = False
    if liso:
        # halo do JPEG em volta das letras (fraco demais p/ contar como tinta):
        # num fundo liso, repinta a zona toda em volta do texto
        zona = mascara_retangulos(g.linhas, x0, y0, x1, y1, int(g.corpo * 0.4) + 3)
        if r.fechada:
            apagar |= zona & r.area
        elif r.fundo is not None:
            apagar |= zona & r.fundo      # halo do JPEG cai dentro do 'fundo'
        jan[apagar] = np.array(g.cor, np.uint8)
    else:
        reconstruir(img, x0, y0, x1, y1, apagar)
    if r.fundo is not None:
        # espaço livre p/ o texto novo = fundo + o que foi apagado
        # (desenho que ficou dentro da região não pode ser coberto)
        sobrou = r.area & ~r.fundo & ~apagar           # desenho que ficou
        livre = fechar_furinhos(r.area & (r.fundo | apagar))
        r.area = livre & ~dilatar(sobrou, 4) if sobrou.any() else livre
    # nunca menos espaço que o texto original ocupava (senão cai no
    # 'não coube' e a letra sai por cima dos vizinhos)
    rect = mascara_retangulos(g.linhas, x0, y0, x1, y1, 0)
    if (r.area & rect).sum() < 0.8 * rect.sum():
        r.area = r.area | rect


# ==========================================================================
# Diagramação (encaixe do texto)
# ==========================================================================

@dataclass
class Plano:
    tam: int
    linhas: list[str]
    centros: list[tuple[float, float]]    # coordenadas da página
    transbordou: bool = False
    balao_extra: tuple | None = None      # balão maior desenhado por cima


NBSP = "\u00a0"


def colar_curtas(palavras: list[str]) -> list[str]:
    """Palavras de 1–2 letras ('o', 'de', 'é', 'um') não ficam sozinhas no
    fim da linha: grudam na palavra seguinte (espaço inquebrável)."""
    saida: list[str] = []
    i = 0
    while i < len(palavras):
        p = palavras[i]
        while (i + 1 < len(palavras) and len(re.sub(r"\W", "", p.split(NBSP)[-1])) <= 2
               and re.sub(r"\W", "", p.split(NBSP)[-1]) and not re.search(r"[.!?,;:]$", p)):
            i += 1
            p = p + NBSP + palavras[i]
        saida.append(p)
        i += 1
    return saida


def qualidade(linhas: list[str]) -> float:
    """Penaliza linhas feias: palavra minúscula sozinha, última linha órfã."""
    if len(linhas) <= 1:
        return 1.0
    nota = 1.0
    for i, l in enumerate(linhas):
        letras = re.sub(r"\W", "", l)
        if len(l.split()) == 1 and len(letras) <= 2:
            nota *= 0.7
        elif i == len(linhas) - 1 and len(letras) <= 3:
            nota *= 0.85
    return nota


class Diagramador:
    def __init__(self, fonte: Fonte):
        self.fonte = fonte
        self._larg: dict = {}

    LIMITE_CACHE = 200_000       # servidor ligado o dia todo: não cresce sem fim

    def largura(self, s: int, t: str) -> float:
        k = (s, t)
        v = self._larg.get(k)
        if v is None:
            if len(self._larg) > self.LIMITE_CACHE:
                self._larg.clear()
            v = self._larg[k] = self.fonte.get(s).getlength(t.replace(NBSP, " "))
        return v

    def altura_linha(self, s: int) -> int:
        asc, desc = self.fonte.get(s).getmetrics()
        return max(int(round(s * 1.08)), int(round((asc + desc) * 0.95)))

    @staticmethod
    def vaos(area: np.ndarray, c: int):
        """Para cada linha de pixels: trecho livre que contém a coluna c."""
        H, W = area.shape
        c = min(max(int(c), 0), W - 1)
        ok = area[:, c].copy()
        dir_ = area[:, c:]
        r = np.argmin(dir_, axis=1)
        r[dir_.all(axis=1)] = dir_.shape[1]
        direita = c + r - 1
        esq_ = area[:, :c + 1][:, ::-1]
        l_ = np.argmin(esq_, axis=1)
        l_[esq_.all(axis=1)] = esq_.shape[1]
        esquerda = c - l_ + 1
        return ok, esquerda, direita

    @staticmethod
    def larguras(vaos, topo: float, n: int, lh: int, padx: float, pady: float):
        ok, esq, dir_ = vaos
        H = len(ok)
        res = []
        for i in range(n):
            a = int(round(topo + i * lh))
            b = int(round(topo + (i + 1) * lh))
            a2 = int(round(a - (pady if i == 0 else 0)))
            b2 = int(round(b + (pady if i == n - 1 else 0)))
            if a2 < 0 or b2 > H or a >= b:
                return None
            if not ok[a2:b2].all():
                return None
            L = esq[a2:b2].max() if i in (0, n - 1) else esq[a:b].max()
            R = dir_[a2:b2].min() if i in (0, n - 1) else dir_[a:b].min()
            w = R - L + 1 - 2 * padx
            if w <= 4:
                return None
            res.append((w, (L + R + 1) / 2, (a + b) / 2))
        return res

    def quebrar(self, palavras: list[str], s: int, ws: list[float], hifen: bool):
        linhas, atual, k = [], "", 0
        fila = palavras[::-1]                   # pilha: tirar do fim é O(1)
        while fila:
            if k >= len(ws):
                return None
            p = fila[-1]
            t = f"{atual} {p}" if atual else p
            if self.largura(s, t) <= ws[k]:
                atual = t
                fila.pop()
                continue
            if atual:
                linhas.append(atual)
                atual = ""
                k += 1
                continue
            if NBSP in p:                       # desfaz a cola antes de hifenizar
                fila[-1:] = p.split(NBSP)[::-1]
                continue
            if not hifen or len(p) < 4:
                return None
            corte = 0
            for j in range(len(p) - 2, 1, -1):
                if self.largura(s, p[:j] + "-") <= ws[k]:
                    corte = j
                    break
            if not corte:
                return None
            linhas.append(p[:corte] + "-")
            fila[-1] = p[corte:]
            k += 1
        if atual:
            linhas.append(atual)
        return linhas

    def tentar(self, palavras, s, vaos, cy, padx, pady, hifen):
        lh = self.altura_linha(s)
        H = len(vaos[0])
        # nº mínimo de linhas: o texto inteiro não cabe em menos que isso
        # nem na linha mais larga da área (pula tentativas impossíveis)
        ok, esq, dir_ = vaos
        n_min = 1
        if ok.any():
            wmax = float((dir_[ok] - esq[ok] + 1).max()) - 2 * padx
            esp = self.largura(s, " ")
            total = self.largura(s, " ".join(palavras))
            if wmax > 4:
                n_min = max(1, int((total + esp) / (wmax + esp)))
        for n in range(n_min, max(1, H // lh) + 1):
            larg = self.larguras(vaos, cy - n * lh / 2, n, lh, padx, pady)
            if larg is None:
                if n * lh > H:
                    break
                continue
            linhas = self.quebrar(palavras, s, [w for w, _, _ in larg], hifen)
            if linhas is None:
                continue
            if len(linhas) < n:
                n2 = len(linhas)
                l2 = self.larguras(vaos, cy - n2 * lh / 2, n2, lh, padx, pady)
                if l2 and all(self.largura(s, t) <= w + 0.5 for t, (w, _, _) in zip(linhas, l2)):
                    return linhas, l2
                continue
            # equilibra: linhas com larguras parecidas (sem "viúva" sozinha)
            lo, hi = 0.5, 1.0
            melhor = linhas
            for _ in range(7):
                f = (lo + hi) / 2
                t2 = self.quebrar(palavras, s, [w * f for w, _, _ in larg], hifen)
                if t2 is not None and len(t2) <= n:
                    hi, melhor = f, t2
                else:
                    lo = f
            if len(melhor) == n:
                # última linha com uma palavra curta sozinha? aperta um pouco
                # mais as larguras até descer uma palavra junto (sem mudar n)
                if n >= 2 and len(melhor[-1].split()) == 1 and \
                        len(re.sub(r"\W", "", melhor[-1])) <= 5:
                    f = hi
                    while f > 0.45:
                        f -= 0.03
                        t3 = self.quebrar(palavras, s, [w * f for w, _, _ in larg], hifen)
                        if t3 is None or len(t3) > n:
                            break
                        if len(t3) == n and len(t3[-1].split()) >= 2:
                            melhor = t3
                            break
                return melhor, larg
            return linhas, larg
        return None

    def _melhor_tamanho(self, palavras, vaos, cy, smin, smax, padx, hifen):
        def ok(s):
            return self.tentar(palavras, s, vaos, cy, padx, padx * 0.8, hifen)
        if ok(smin) is None:
            return None
        lo, hi = smin, max(smin, smax)
        while lo < hi:
            mid = (lo + hi + 1) // 2
            if ok(mid) is not None:
                lo = mid
            else:
                hi = mid - 1
        return lo, ok(lo)

    def encaixar(self, texto: str, reg: Regiao, centros, smin: int, smax: int,
                 pad: float) -> Plano:
        soltas = texto.split()
        if not soltas:
            return Plano(smin, [], [])
        coladas = colar_curtas(soltas)
        # sem palavra curta para colar as duas listas são iguais: uma conta só
        variantes = ((coladas, 1.0),) if coladas == soltas else ((coladas, 1.0), (soltas, 0.9))
        melhor, melhor_nota = None, -1.0
        for (cx, cy) in centros:
            vaos = self.vaos(reg.area, cx - reg.x0)
            for padx, hifen in ((pad, False), (pad, True), (pad * 0.3, True)):
                achou = False
                for palavras, bonus in variantes:
                    r = self._melhor_tamanho(palavras, vaos, cy - reg.y0, smin, smax, padx, hifen)
                    if r is None:
                        continue
                    achou = True
                    tam, (linhas, larg) = r
                    # colado vale um pouco mais (tipografia melhor)
                    nota = tam * bonus * (1.0 if padx == pad else 0.85) * qualidade(linhas)
                    if nota > melhor_nota:
                        melhor_nota = nota
                        melhor = Plano(tam, [l.replace(NBSP, " ") for l in linhas],
                                       [(reg.x0 + xc, reg.y0 + yc) for _, xc, yc in larg])
                if achou:
                    break
            if melhor_nota >= smax:
                break             # nota máxima possível: os outros centros não ganham
        if melhor is not None:
            return melhor
        # nada coube: tamanho mínimo num bloco de proporção ~1.6:1 e um balão
        # maior desenhado por cima (como os scanlators fazem)
        cx, cy = centros[0]
        lh = self.altura_linha(smin)
        larg_area = max(40, int(reg.area.any(axis=0).sum() * 0.8))
        escolha = None
        for larg in range(larg_area, larg_area * 4, max(8, larg_area // 8)):
            linhas = self.quebrar(colar_curtas(soltas), smin, [larg] * 60, True)
            if not linhas:
                continue
            w = max(self.largura(smin, l) for l in linhas)
            h = len(linhas) * lh
            nota = abs(np.log((w / max(h, 1)) / 1.6))
            if escolha is None or nota < escolha[0]:
                escolha = (nota, linhas, w, h)
        if escolha is None:
            escolha = (0, [texto], self.largura(smin, texto), lh)
        _, linhas, w, h = escolha
        linhas = [l.replace(NBSP, " ") for l in linhas]
        topo = cy - h / 2
        extra = (cx - w / 2 / 0.78, cy - h / 2 / 0.74, cx + w / 2 / 0.78, cy + h / 2 / 0.74)
        return Plano(smin, linhas, [(cx, topo + (i + 0.5) * lh) for i in range(len(linhas))],
                     True, extra)


def centros_candidatos(g: Grupo) -> list[tuple[float, float]]:
    x1, y1, x2, y2 = g.caixa
    tx, ty = (x1 + x2) / 2, (y1 + y2) / 2
    r = g.regiao
    ys, xs = np.nonzero(r.area)
    if len(xs) == 0:
        return [(tx, ty)]
    rx, ry = r.x0 + xs.mean(), r.y0 + ys.mean()
    if len(xs) > 12 * max(1, (x2 - x1) * (y2 - y1)):
        # região enorme (fundo de quadro): o lugar certo é onde estava o texto
        return [(tx, ty), ((3 * tx + rx) / 4, (3 * ty + ry) / 4)]
    cands = [((tx + rx) / 2, (ty + ry) / 2), (tx, ty), (rx, ry)]
    if g.tipo == "balao":
        hb = ys.max() - ys.min()
        cands += [(cands[0][0], cands[0][1] + d * hb) for d in (-0.08, 0.08)]
    return cands


def _texto_centrado(draw, xy, t, f, **kw):
    try:
        draw.text(xy, t, font=f, anchor="mm", **kw)
    except (ValueError, TypeError):          # fonte bitmap antiga: sem 'anchor'
        x0, y0, x1, y1 = draw.textbbox((0, 0), t, font=f)
        draw.text((xy[0] - (x1 - x0) / 2, xy[1] - (y1 - y0) / 2), t, font=f, **kw)


def cores_do_grupo(g: Grupo) -> tuple[tuple, tuple]:
    """(cor do texto, cor do contorno) com bom contraste."""
    if g.tipo == "arte":
        # padrão das scans: branco com contorno preto (lê em qualquer fundo),
        # a não ser que a onomatopeia original seja bem colorida
        c = g.cor_texto
        if c and max(c) - min(c) > 80 and _lum(c) > 60:
            return c, (10, 10, 10)
        return (255, 255, 255), (10, 10, 10)
    fundo_escuro = _lum(g.cor) < 120
    padrao = (255, 255, 255) if fundo_escuro else (20, 20, 20)
    txt = g.cor_texto or padrao
    if abs(_lum(txt) - _lum(g.cor)) < 90:
        txt = padrao                      # cor original sem contraste: ignora
    # texto preto "puro" fica mais limpo que cinza-escuro de JPEG
    if _lum(txt) < 60 and max(txt) - min(txt) < 30:
        txt = (20, 20, 20)
    elif _lum(txt) > 200 and max(txt) - min(txt) < 30:
        txt = (255, 255, 255)
    borda = (10, 10, 10) if _lum(txt) > 128 else (255, 255, 255)
    return txt, borda


def desenhar(img_pil: Image.Image, grupos: list[Grupo], fonte: Fonte, estilo: str):
    draw = ImageDraw.Draw(img_pil)
    for g in grupos:
        p: Plano = g.plano
        if p is None or not p.linhas:
            continue
        f = fonte.get(p.tam)
        cor_txt, cor_borda = cores_do_grupo(g)
        if p.balao_extra and g.tipo != "arte":
            contorno = (20, 20, 20) if _lum(g.cor) > 120 else (235, 235, 235)
            draw.ellipse(p.balao_extra, fill=tuple(g.cor), outline=contorno,
                         width=max(2, p.tam // 9))
            for t, (cx, cy) in zip(p.linhas, p.centros):
                _texto_centrado(draw, (cx, cy), t, f, fill=cor_txt)
            continue
        if g.tipo == "arte" or p.transbordou:
            borda = max(2, p.tam // 11)
        elif g.tipo == "liso":
            borda = max(1, p.tam // 12)
        else:
            borda = 0
        for t, (cx, cy) in zip(p.linhas, p.centros):
            _texto_centrado(draw, (cx, cy), t, f, fill=cor_txt,
                            stroke_width=borda, stroke_fill=cor_borda)


# ==========================================================================
# Motor: uma página inteira
# ==========================================================================

@dataclass
class Resultado:
    imagem: Image.Image
    estado: str                   # ok | sem_texto | falha_ocr | falha_traducao
    baloes: int = 0


# --------------------------------------------------------------------------
# Balão cortado entre duas páginas (webtoon fatiado): a metade de baixo da
# página e a de cima da seguinte são uma frase só. Mesmas regras do app
# (app/lib/nucleo/emenda.dart).
# --------------------------------------------------------------------------

def _caminho_livre(img: np.ndarray, cor, x1: int, x2: int, ya: int, yb: int) -> bool:
    """>= 80% das colunas do texto, entre ya e yb, só com a cor do fundo."""
    if yb <= ya:
        return True
    passo = max(1, (x2 - x1) // 24)
    cols = list(range(max(0, x1), min(img.shape[1], x2), passo))
    if not cols:
        return False
    faixa = img[ya:yb, cols]
    livres = (dist_cor(faixa, cor) <= 40).all(axis=0)
    return livres.mean() >= 0.8


def _toca_linha(r: Regiao, y: int) -> bool:
    ry = y - r.y0
    return 0 <= ry < r.area.shape[0] and bool(r.area[ry].any())


def falas_na_borda(img: np.ndarray, falas: list[Grupo], cima_ok: bool = True,
                   baixo_ok: bool = True) -> list[tuple[str, bool, float, float, Grupo]]:
    """Falas que continuam além da borda: texto a até 3 letras da borda com
    caminho livre até ela, ou balão cuja região toca a borda (o corte abre o
    contorno e o balão nem sempre é reconhecido). Frase terminada não conta.
    Devolve (texto, embaixo, x1, x2 em fração da largura, grupo)."""
    H, W = img.shape[:2]
    res = []
    for g in falas:
        if not g.original.strip():
            continue
        x1, y1, x2, y2 = g.caixa
        perto = 3 * g.altura_letra
        cima = cima_ok and y1 <= perto and _caminho_livre(img, g.cor, x1, x2, 0, y1)
        baixo = baixo_ok and y2 >= H - perto and _caminho_livre(img, g.cor, x1, x2, y2, H)
        if g.tipo == "balao" and g.regiao is not None:
            cima = cima or (cima_ok and (_toca_linha(g.regiao, 0) or _toca_linha(g.regiao, 1)))
            baixo = baixo or (baixo_ok and (_toca_linha(g.regiao, H - 1) or _toca_linha(g.regiao, H - 2)))
        if cima == baixo:
            continue
        if baixo and re.search(r"[.!?。！？…][\"”’」』)）]*$", g.original.strip()):
            continue                      # frase terminada não continua
        res.append((g.original, baixo, x1 / W, x2 / W, g))
    return res


def parear_bordas(da_pagina, da_seguinte):
    """Metade de baixo de uma página com a de cima da seguinte: as que se
    sobrepõem na horizontal (>= 30% da mais estreita); cada uma num par só."""
    pares = []
    for a in (b for b in da_pagina if b[1]):
        for b in (c for c in da_seguinte if not c[1]):
            sob = min(a[3], b[3]) - max(a[2], b[2])
            ref = min(a[3] - a[2], b[3] - b[2])
            if ref > 0 and sob >= 0.3 * ref:
                pares.append((sob / ref, a, b))
    pares.sort(key=lambda p: -p[0])
    usados, res = set(), []
    for _, a, b in pares:
        if id(a) in usados or id(b) in usados:
            continue
        usados.update((id(a), id(b)))
        res.append((a, b))
    return res


def juntar_falas(a: str, b: str, idioma: str) -> str:
    return a.strip() + IDIOMAS[idioma][3] + b.strip()


def repartir(traducao: str, a: str, b: str) -> tuple[str, str]:
    """Reparte a tradução da frase inteira entre as duas páginas, na
    proporção do original, no espaço mais perto. Uma palavra só: fica em cima
    e a de baixo recebe "…" (vazio deixaria o original)."""
    t = traducao.strip()
    la, lb = len(re.sub(r"\s", "", a)), len(re.sub(r"\s", "", b))
    if not t or la + lb == 0:
        return t, ""
    alvo = round(len(t) * la / (la + lb))
    espacos = [i for i, c in enumerate(t) if c == " "]
    if not espacos:
        return t, "…"
    corte = min(espacos, key=lambda i: abs(i - alvo))
    p1, p2 = t[:corte].strip(), t[corte:].strip()
    if not p1 or not p2:
        return t, "…"
    return p1, p2


class Motor:
    def __init__(self, origem: str, destino: str = "pt", fonte: str | None = None,
                 ocr: str = "auto", chave: str | None = None, estilo: str = "auto",
                 sfx: str | None = None):
        self.origem = origem
        self.estilo = estilo
        sfx = sfx or os.environ.get("TRADUTOR_SFX", "auto")
        self.sfx = sfx if sfx in ("auto", "traduzir", "manter") else "auto"
        self.sfx_padrao = self.sfx            # --sfx / TRADUTOR_SFX
        self.leitor = criar_leitor(origem, ocr, chave)
        self.tradutor = Tradutor(origem, destino)
        caminho = achar_fonte(fonte)
        if not caminho:
            log("[!] Nenhuma fonte TTF encontrada; usando a padrão (feia).")
        else:
            log(f"[i] Fonte: {Path(caminho).name}")
        self.fonte = Fonte(caminho)
        self.diag = Diagramador(self.fonte)
        self.cache_ocr = CacheOCR()
        # metade de baixo de balão cortado, já traduzida pela página anterior:
        # (imagem da página seguinte, [(x1, x2, tradução)])
        self._para_seguinte: tuple[object, list] | None = None

    def preler(self, imagens: list[Image.Image]) -> list[Image.Image | None]:
        """Lê várias páginas de uma vez (OCR.space: junta tudo em poucos
        pedidos) e guarda no cache; o processamento depois só usa o cache.
        Devolve as imagens já preparadas (None = inválida), com a chave do
        cache anotada: processar() reaproveita e não decodifica/calcula de novo.
        Leitor local (EasyOCR) não ganha nada lendo em bloco e atrasaria a
        1ª página: aí não faz nada."""
        if not getattr(self.leitor, "junta_paginas", False) or len(imagens) < 2:
            return list(imagens)
        prontas: list[Image.Image | None] = []
        arrays, chaves = [], []
        for im in imagens:
            try:
                im = preparar_imagem(im)
            except Exception:
                prontas.append(None)
                continue
            prontas.append(im)
            if im.height > self.SEGMENTO * 4 // 3:
                continue                      # gigante: vai em pedaços depois
            a = np.array(im)
            k = self.cache_ocr.chave(a, self.origem, self.leitor.nome)
            im._tm_chave = k
            if self.cache_ocr.get(k) is None:
                arrays.append(a)
                chaves.append(k)
            del a
        if len(arrays) < 2:
            return prontas
        antes = getattr(self.leitor, "pedidos", 0)
        resultados = self.leitor.ler_paginas(arrays)
        for k, (linhas, ok) in zip(chaves, resultados):
            if ok:
                self.cache_ocr.put(k, linhas)
        gastos = getattr(self.leitor, "pedidos", 0) - antes
        if gastos:
            log(f"   OCR: {len(arrays)} páginas lidas com {gastos} pedido(s)")
        return prontas

    def ler(self, img: np.ndarray, k: str | None = None) -> tuple[list[Linha], bool]:
        k = k or self.cache_ocr.chave(img, self.origem, self.leitor.nome)
        linhas = self.cache_ocr.get(k)
        if linhas is not None:
            return linhas, True
        linhas = self.leitor.ler(img)
        if not self.leitor.falhou:
            self.cache_ocr.put(k, linhas)
        return linhas, not self.leitor.falhou

    SEGMENTO = 12_000        # webtoon numa imagem só: processa em pedaços

    def processar(self, img_pil: Image.Image, seguinte: Image.Image | None = None) -> Resultado:
        """[seguinte]: a próxima página (a mesma imagem que vai no próximo
        processar): balão cortado na borda de baixo é traduzido junto com a
        metade de cima dela."""
        recebidas = []
        anterior = getattr(self, "_para_seguinte", None)
        if anterior is not None and anterior[0] is img_pil:
            recebidas = anterior[1]
        self._para_seguinte = None
        self._recebidas, self._seguinte, self._mandar = recebidas, seguinte, []
        try:
            return self._processar_protegido(img_pil)
        finally:
            if seguinte is not None and self._mandar:
                self._para_seguinte = (seguinte, self._mandar)

    def _processar_protegido(self, img_pil: Image.Image) -> Resultado:
        img_pil = preparar_imagem(img_pil)
        try:
            return self._processar_inteira(img_pil)
        except MemoryError:
            # celular com pouca RAM: reduz a página e tenta uma vez
            if img_pil.width <= 1100:
                raise
            f = 1100 / img_pil.width
            log("[!] Pouca memória: reduzindo a página e tentando de novo.")
            menor = img_pil.resize((1100, max(1, int(img_pil.height * f))), Image.BICUBIC)
            del img_pil
            return self._processar_inteira(menor)

    def _processar_inteira(self, img_pil: Image.Image) -> Resultado:
        if img_pil.height <= self.SEGMENTO * 4 // 3:
            return self._processar(img_pil, True, True)
        # imagem gigante: corta em faixas sem texto (economiza memória no
        # celular) e junta de novo no fim
        img = np.array(img_pil)
        cortes = pontos_de_corte(img, self.SEGMENTO, 0)
        del img
        saida = Image.new("RGB", img_pil.size)
        estados, baloes = [], 0
        for i, (y0, y1) in enumerate(cortes):
            log(f"   trecho {y0}-{y1} de {img_pil.height}px")
            r = self._processar(img_pil.crop((0, y0, img_pil.width, y1)), i == 0, i == len(cortes) - 1)
            saida.paste(r.imagem, (0, y0))
            estados.append(r.estado)
            baloes += r.baloes
        for pior in ("falha_ocr", "falha_traducao", "ok", "sem_texto"):
            if pior in estados:
                return Resultado(saida, pior, baloes)
        return Resultado(saida, "sem_texto", baloes)

    def _metade_de_cima_da_seguinte(self, W: int):
        """Lê só o começo da página seguinte e devolve as falas que continuam
        além da borda de cima dela (x em fração da largura)."""
        seg = preparar_imagem(self._seguinte)
        alt = min(seg.height, max(600, seg.width // 2))
        faixa = np.array(seg.crop((0, 0, seg.width, alt)))
        linhas, ok = self.ler(faixa)
        linhas = filtrar_ruido(linhas, self.origem, faixa.shape[1], faixa.shape[0])
        if not ok or not linhas:
            return []
        grupos = agrupar(faixa, linhas)
        for g in grupos:
            g.original = montar_original(g, self.origem)
        falas = [g for g in grupos if g.tipo != "arte" and vale_traduzir(g.original)]
        return falas_na_borda(faixa, falas, cima_ok=True, baixo_ok=False)

    def _processar(self, img_pil: Image.Image, borda_cima: bool = False,
                   borda_baixo: bool = False) -> Resultado:
        img = np.array(img_pil)
        H, W = img.shape[:2]
        linhas, ocr_ok = self.ler(img, getattr(img_pil, "_tm_chave", None))
        linhas = filtrar_ruido(linhas, self.origem, W, H)
        if not linhas:
            return Resultado(img_pil, "sem_texto" if ocr_ok else "falha_ocr")

        grupos = agrupar(img, linhas)
        for g in grupos:
            g.original = montar_original(g, self.origem)
            if self.origem == "ja":
                novo = self.leitor.reler(img, g)
                if novo:
                    g.original = novo
        grupos = [g for g in grupos if vale_traduzir(g.original)]
        if not grupos:
            return Resultado(img_pil, "sem_texto" if ocr_ok else "falha_ocr")

        # onomatopeias: dicionário primeiro; texto na arte que não é frase
        # nem está no dicionário fica como no original (não estraga o desenho)
        destino = self.tradutor.destino
        prontas: dict[int, str] = {}
        falas, frases_arte = [], []
        for g in grupos:
            sfx = traduzir_sfx(g.original, self.origem, destino)
            if sfx is not None and g.tipo == "liso" and len(g.linhas) <= 2:
                # onomatopeia fora de balão sobre retícula clara/fundo quase liso
                # é texto no desenho: apaga só as letras (com contorno) e
                # reconstrói o fundo, em vez de pintar chapado
                g.tipo = "arte"
                g.regiao = regiao_aberta(img, g)
                marcar_tinta(img, g)
            if g.tipo == "arte" and self.sfx == "manter":
                continue                      # nunca mexe em texto sobre a arte
            if sfx is not None and (g.tipo == "arte" or len(g.linhas) == 1):
                prontas[id(g)] = sfx
            elif g.tipo == "arte":
                if self.sfx == "traduzir" or parece_frase(g.original, self.origem):
                    frases_arte.append(g)
            else:
                falas.append(g)
        falas = ordem_de_leitura(falas, self.origem)
        # balão cortado entre páginas
        bordas = falas_na_borda(img, falas, borda_cima and bool(self._recebidas),
                                borda_baixo and self._seguinte is not None)
        ja_traduzidas: dict[int, str] = {}
        for _, embaixo, x1, x2, g in bordas:          # metade de baixo: veio pronta
            if embaixo:
                continue
            for r in self._recebidas:
                sob, ref = min(x2, r[1]) - max(x1, r[0]), min(x2 - x1, r[1] - r[0])
                if ref > 0 and sob >= 0.3 * ref:
                    ja_traduzidas[id(g)] = r[2]
                    break
        pares = []
        if any(b[1] for b in bordas):
            try:
                pares = parear_bordas(bordas, self._metade_de_cima_da_seguinte(W))
            except Exception as e:
                log(f"   [!] não consegui ler o começo da página seguinte ({e!r})")
        juntas = {id(a[4]): (juntar_falas(a[0], b[0], self.origem), a, b) for a, b in pares}
        enviar = [g for g in falas if id(g) not in ja_traduzidas]
        self.tradutor.falhou = False          # não herda falha da página anterior
        trad_falas = self.tradutor.traduzir(
            [juntas[id(g)][0] if id(g) in juntas else g.original for g in enviar]) if enviar else []
        falhou_falas = self.tradutor.falhou
        trad_falas = list(trad_falas)
        for i, (g, t) in enumerate(zip(enviar, trad_falas)):
            if id(g) in juntas and t:
                _, a, b = juntas[id(g)]
                p1, p2 = repartir(t, a[0], b[0])
                self._mandar.append((b[2], b[3], p2))
                trad_falas[i] = p1
        if juntas:
            log(f"   {len(juntas)} fala(s) cortada(s) traduzida(s) junto com a página seguinte")
        trad_falas_por = {id(g): t for g, t in zip(enviar, trad_falas)}
        trad_falas_por.update(ja_traduzidas)
        trad_falas = [trad_falas_por.get(id(g), "") for g in falas]
        trad_arte = self.tradutor.traduzir([g.original for g in frases_arte]) if frases_arte else []
        self.tradutor.falhou = self.tradutor.falhou or falhou_falas
        traducao = {id(g): t for g, t in zip(falas, trad_falas)}
        traducao.update({id(g): t for g, t in zip(frases_arte, trad_arte)})
        traducao.update(prontas)

        maiusc_origem = sum(_e_maiusculo(l.texto) for l in linhas) > len(linhas) / 2
        validos = []
        for g in grupos:
            t = traducao.get(id(g), "")
            if not t:
                continue          # sem tradução: deixa o original intacto
            g.traducao = self.fonte.limpar(
                arrumar_traducao(t, g.original, self.estilo, maiusc_origem))
            if g.traducao.strip():
                validos.append(g)

        # tamanhos: perto do tamanho original, iguais na página
        # referência da página: cada LINHA conta (grupos de 1 palavra oscilam)
        corpos = [l.corpo for g in validos if g.tipo != "arte" for l in g.linhas]
        corpo_pag = float(np.median(corpos)) if corpos else 0
        # teto SEMPRE ativo (antes só valia com 3+ balões): nada de letra gigante
        teto_fala = W / 22
        if corpo_pag:
            teto_fala = min(teto_fala, max(1.35 * corpo_pag, W / 70))
        teto_arte = W / 10 if not corpo_pag else min(W / 10, max(3 * corpo_pag, W / 30))
        for g in validos:
            if g.tipo == "arte":
                base = min(g.corpo, teto_arte)
            else:
                base = min(max(g.corpo, 0.9 * corpo_pag), teto_fala)
            g.tamanho_max = max(10, self.fonte.tamanho_para_maiuscula(base * 1.02))
        self._caixas = [(id(g), g.caixa) for g in validos]
        prontos = []
        for g in validos:            # limpa antes: define o espaço livre real
            r = g.regiao
            hh, ww = r.area.shape
            copia = img[r.y0:r.y0 + hh, r.x0:r.x0 + ww].copy()
            area = r.area.copy()
            try:
                limpar_grupo(img, g)
                prontos.append(g)
            except Exception as e:    # um balão ruim não estraga a página
                log(f"   [!] balão pulado na limpeza ({e!r})")
                img[r.y0:r.y0 + hh, r.x0:r.x0 + ww] = copia
                r.area = area
        validos = prontos
        smin_pag = max(9, int(min(W, 1600) / 105))
        for g in validos:
            try:
                g.plano = self._planejar(g, smin_pag)
            except Exception as e:
                log(f"   [!] balão sem encaixe ({e!r})")
                g.plano = None
        tams = [g.plano.tam for g in validos if g.plano and g.tipo == "balao"
                and not g.plano.transbordou]
        if len(tams) >= 3:
            ref = float(np.median(tams))
            for g in validos:
                if g.tipo == "arte" or g.plano is None:
                    continue      # onomatopeia pode (e deve) ser grande
                if g.plano.tam > ref * 1.3 and g.tamanho_max > ref * 1.3:
                    g.tamanho_max = int(ref * 1.3)
                    try:
                        g.plano = self._planejar(g, smin_pag)
                    except Exception:
                        pass

        saida = Image.fromarray(img)
        desenhar(saida, [g for g in validos if g.plano is not None], self.fonte, self.estilo)
        estado = "ok" if ocr_ok and not self.tradutor.falhou else (
            "falha_traducao" if ocr_ok else "falha_ocr")
        return Resultado(saida, estado, len(validos))

    def _planejar(self, g: Grupo, smin_pag: int) -> Plano:
        r = g.regiao
        ys, xs = np.nonzero(r.area)
        bw = (xs.max() - xs.min() + 1) if len(xs) else 50
        bh = (ys.max() - ys.min() + 1) if len(ys) else 20
        pad = max(3.0, 0.09 * min(bw, bh)) if g.tipo == "balao" else 2.0
        smin = min(max(smin_pag, int(g.tamanho_max * 0.55)), g.tamanho_max)
        smin = max(8, smin)
        centros = centros_candidatos(g)
        p = self.diag.encaixar(g.traducao, r, centros, smin, max(smin, g.tamanho_max), pad)
        if p.transbordou and smin > 7:
            # não coube: tenta com letra menor e menos margem antes de
            # recorrer a um balão extra por cima
            smin2 = max(7, int(smin * 0.7))
            p2 = self.diag.encaixar(g.traducao, r, centros[:2], smin2, smin, pad * 0.5)
            if not p2.transbordou:
                return p2
            p = p2
        if p.balao_extra:
            # a elipse não pode tampar outro balão/texto da página
            ex = p.balao_extra
            for gid, (a, b, c, d) in getattr(self, "_caixas", []):
                if gid != id(g) and a < ex[2] and c > ex[0] and b < ex[3] and d > ex[1]:
                    p.balao_extra = None
                    break
        return p


# ==========================================================================
# Entrada / saída
# ==========================================================================

def preparar_imagem(img: Image.Image) -> Image.Image:
    """RGB, sem transparência e na orientação certa. Se já estiver assim,
    devolve a própria imagem (sem cópia)."""
    try:
        girada = img.getexif().get(0x0112, 1) not in (0, 1)
    except Exception:
        girada = False
    if img.mode == "RGB" and not girada and not getattr(img, "is_animated", False):
        return img
    try:
        img = ImageOps.exif_transpose(img)       # fotos de celular giradas
    except Exception:
        pass
    if getattr(img, "is_animated", False):
        img.seek(0)
    if img.mode in ("I;16", "I;16B", "I;16L", "I", "F"):
        a = np.asarray(img, dtype=np.float64)       # 16 bits: converter direto
        topo = 65535.0 if a.max() > 255 else 255.0   # deixaria tudo branco
        return Image.fromarray(np.clip(a / topo * 255, 0, 255).astype(np.uint8)).convert("RGB")
    if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
        fundo = Image.new("RGB", img.size, (255, 255, 255))
        fundo.paste(img.convert("RGBA"), mask=img.convert("RGBA").split()[-1])
        return fundo
    return img.convert("RGB")


LIMITE_JPEG = 60000          # JPEG não aceita mais que 65535 px de lado


def salvar_pagina(img: Image.Image, pasta: Path, k: str, qualidade: int = 90) -> list[str]:
    """Salva como k.jpg; páginas gigantes (webtoon numa imagem só) viram
    k.jpg, k-2.jpg, k-3.jpg... Remove partes velhas de uma versão anterior."""
    for velho in pasta.glob(f"{k}-*.jpg"):
        try:
            velho.unlink()
        except OSError:
            pass
    nomes = []
    for i, y in enumerate(range(0, img.height, LIMITE_JPEG)):
        parte = img.crop((0, y, img.width, min(img.height, y + LIMITE_JPEG)))
        nome = f"{k}.jpg" if i == 0 else f"{k}-{i + 1}.jpg"
        tmp = pasta / (nome + ".tmp")
        parte.save(tmp, "JPEG", quality=qualidade)
        substituir(tmp, pasta / nome)
        nomes.append(nome)
    return nomes


LIMITE_PRONTAS = 60_000_000    # pixels de páginas já abertas guardados entre pré-leitura e processamento


def guardar_prontas(chaves: list, imagens: list) -> dict:
    """Páginas que a pré-leitura já abriu e preparou: o processamento usa
    direto (não decodifica nem calcula o hash de novo). Até LIMITE_PRONTAS
    pixels, para não estourar a memória do celular com webtoon."""
    saida, total = {}, 0
    for k, im in zip(chaves, imagens):
        if im is None:
            continue
        total += im.width * im.height
        if total > LIMITE_PRONTAS:
            break
        saida[k] = im
    return saida


def ordem_natural(nome: str):
    return [int(p) if p.isdigit() else p.lower() for p in re.split(r"(\d+)", nome)]


ORDENS_PAGINAS = {"auto": "Automática", "nome": "Nome do arquivo", "data": "Hora do download",
                  "selecao": "Ordem em que escolhi"}
_NOME_ALEATORIO = re.compile(r"[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}|[0-9a-f]{16,}|^[0-9a-z_-]{20,}$", re.I)


def nomes_tem_ordem(nomes: list[str]) -> bool:
    """O nome diz a ordem? Todos com número de página, números diferentes e
    sem cara de nome aleatório (UUID/hash de site, que embaralha as páginas)."""
    if len(nomes) < 2:
        return True
    numeros = set()
    for n in nomes:
        b = Path(n).stem
        if _NOME_ALEATORIO.search(b):
            return False
        achados = re.findall(r"\d+", b)
        if not achados:
            return False
        numeros.add(achados[-1].lstrip("0") or "0")
    return len(numeros) == len(nomes)


def ordenar_paginas(arqs: list[dict], modo: str = "auto") -> tuple[list[dict], str]:
    """arqs: {"nome", "data" (ms ou None), "selecao"}. auto: nome se ele tem
    ordem; senão hora do download (se todas diferentes); senão a seleção."""
    usado = modo
    if modo == "auto":
        datas = [a.get("data") for a in arqs]
        if nomes_tem_ordem([a["nome"] for a in arqs]):
            usado = "nome"
        elif None not in datas and len(set(datas)) == len(datas):
            usado = "data"
        else:
            usado = "selecao"
    if usado == "nome":
        chave = lambda a: (ordem_natural(a["nome"]), a["selecao"])
    elif usado == "data":
        chave = lambda a: (a.get("data") if a.get("data") is not None else float("inf"), a["selecao"])
    else:
        usado, chave = "selecao", lambda a: a["selecao"]
    return sorted(arqs, key=chave), usado


def chave_arquivo_pagina(nome: str):
    """'001.jpg' < '001-2.jpg' < '001-10.jpg' < '002.jpg' (partes de uma
    página gigante logo depois dela, na ordem certa)."""
    m = re.fullmatch(r"(\d+)(?:-(\d+))?\.\w+", nome)
    if not m:
        return (float("inf"), 0, nome)
    return (int(m.group(1)), int(m.group(2) or 1), nome)


def imagem_valida(dados: bytes) -> bool:
    """Só lê o cabeçalho (rápido): serve para aceitar o envio sem
    decodificar cada página inteira no celular."""
    try:
        with Image.open(io.BytesIO(dados)) as img:
            return img.width >= 50 and img.height >= 50
    except Exception:
        return False


def abrir_imagem(dados: bytes) -> Image.Image | None:
    try:
        img = Image.open(io.BytesIO(dados))
        img.load()
        if img.width < 50 or img.height < 50:
            return None
        return img
    except Exception:
        return None


def ler_zip(dados: bytes) -> list[tuple[str, bytes]]:
    saida = []
    try:
        with zipfile.ZipFile(io.BytesIO(dados)) as z:
            nomes = [n for n in z.namelist()
                     if Path(n).suffix.lower() in EXTENSOES_IMG
                     and "__MACOSX" not in n and not Path(n).name.startswith(".")]
            if nomes_tem_ordem(nomes):      # nome aleatório: fica a ordem do próprio arquivo
                nomes.sort(key=ordem_natural)
            for n in nomes:
                saida.append((Path(n).name, z.read(n)))
    except zipfile.BadZipFile:
        log("[!] Arquivo .zip/.cbz corrompido.")
    return saida


def carregar_entrada(caminho: Path) -> list[tuple[str, bytes]]:
    if caminho.is_dir():
        arqs = sorted((p for p in caminho.iterdir() if p.suffix.lower() in EXTENSOES_IMG),
                      key=lambda p: ordem_natural(p.name))
        return [(p.name, p.read_bytes()) for p in arqs]
    if caminho.suffix.lower() in {".zip", ".cbz"}:
        return ler_zip(caminho.read_bytes())
    return [(caminho.name, caminho.read_bytes())]


def cmd_traduzir(args):
    entrada = Path(args.entrada)
    paginas = carregar_entrada(entrada)
    if not paginas:
        sys.exit("Nenhuma imagem encontrada.")
    saida = Path(args.saida or f"{entrada.stem}_traduzido")
    saida.mkdir(parents=True, exist_ok=True)
    for velho in saida.glob("*.jpg"):      # páginas de uma rodada anterior
        if re.fullmatch(r"\d{3,5}(-\d+)?\.jpg", velho.name):
            velho.unlink(missing_ok=True)
    motor = Motor(args.de, args.para, args.fonte, args.ocr, args.chave, args.estilo,
                  getattr(args, "sfx", None))
    falhas = 0
    prontas: dict[int, Image.Image] = {}
    seguinte: tuple[int, Image.Image] | None = None   # página seguinte já aberta
    em_bloco = getattr(motor.leitor, "junta_paginas", False)
    for i, (nome, dados) in enumerate(paginas, 1):
        if em_bloco and (i - 1) % 8 == 0:   # nuvem: 8 páginas por vez = menos pedidos
            idx = list(range(i, min(i + 8, len(paginas) + 1)))
            bloco = [abrir_imagem(paginas[j - 1][1]) for j in idx]
            try:
                lidas = motor.preler([b for b in bloco if b is not None])
                validos = [j for j, b in zip(idx, bloco) if b is not None]
                prontas = guardar_prontas(validos, lidas)
            except Exception as e:
                log(f"[!] Pré-leitura falhou ({e!r}); lendo página por página.")
                prontas = {}
            del bloco
        log(f"[{i}/{len(paginas)}] {nome}")
        img = prontas.pop(i, None)
        if seguinte is not None and seguinte[0] == i:
            img = seguinte[1]        # a mesma imagem: recebe a metade do balão cortado
        if img is None:
            img = abrir_imagem(dados)
        if img is None:
            log("   imagem inválida, pulando")
            falhas += 1
            continue
        prox = None
        if i < len(paginas):
            prox = prontas.get(i + 1) or abrir_imagem(paginas[i][1])
        seguinte = (i + 1, prox) if prox is not None else None
        try:
            res = motor.processar(img, prox)
        except Exception as e:            # uma página ruim não derruba o capítulo
            log(f"   [!] erro nesta página ({e!r}); mantendo a original")
            res = Resultado(preparar_imagem(img), "falha_traducao")
        if res.estado.startswith("falha"):
            falhas += 1
            log(f"   ⚠ {res.estado}")
        try:
            salvar_pagina(res.imagem, saida, f"{i:03d}" if len(paginas) < 1000 else f"{i:05d}", 92)
        except OSError as e:
            log(f"   [!] não consegui salvar ({e}); espaço no aparelho?")
            falhas += 1
    _gravar_cache_traducao()
    if args.cbz:
        cbz = saida.with_suffix(".cbz")
        with zipfile.ZipFile(cbz, "w") as z:
            for p in sorted(saida.glob("*.jpg"), key=lambda p: chave_arquivo_pagina(p.name)):
                z.write(p, p.name)
        log(f"CBZ gerado: {cbz}")
    log(f"Pronto! {len(paginas) - falhas}/{len(paginas)} páginas ok em: {saida.resolve()}")


# ==========================================================================
# Interface web (celular)
# ==========================================================================

CSS = """body{font-family:system-ui,sans-serif;background:#111;color:#eee;margin:0 auto;padding:16px;max-width:560px}
h1{font-size:1.35rem}label{display:block;margin:14px 0 6px;color:#aaa}
select,input,button{width:100%;padding:12px;border-radius:10px;border:1px solid #333;background:#1c1c1c;color:#eee;font-size:1rem;box-sizing:border-box}
button{background:#e94560;border:0;font-weight:700;margin-top:18px}
.cap{display:flex;justify-content:space-between;padding:12px;margin:8px 0;background:#1c1c1c;border-radius:10px;color:#eee;text-decoration:none}
.st{color:#aaa;font-size:.85rem}.ok{color:#6c6}.er{color:#f77}.pr{color:#fc6}"""

PAGINA_INICIAL = """<!doctype html><html lang="pt-br"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Tradutor de Mangá</title><style>{css}</style></head><body>
<h1>📖 Tradutor de Mangá / Manhwa / Manhua</h1>
<form id="f" method="post" action="/traduzir" enctype="multipart/form-data">
<label>Idioma original</label><select name="de">{opcoes}</select>
<label>Traduzir para</label><select name="para">{opcoes_para}</select>
<label>Estilo das letras</label><select name="estilo">{opcoes_estilo}</select>
<label>Onomatopeias e texto no desenho</label><select name="sfx">{opcoes_sfx}</select>
<label>Páginas (várias imagens, .zip ou .cbz)</label>
<input type="file" id="arqs" name="arquivos" multiple accept="image/*,.zip,.cbz">
<label>Ordem das páginas (imagens soltas)</label><select name="ordem_paginas">{opcoes_ordem_paginas}</select>
<input type="hidden" name="arquivos_info" id="arqinfo">
{campo_chave}<label>Nome do capítulo</label><input name="nome" placeholder="ex.: Solo Leveling 12">
<button>Traduzir</button></form><p id="st" class="pr"></p>
<div style="display:flex;align-items:center;justify-content:space-between;gap:10px;margin-top:26px">
<h2 style="font-size:1.1rem;margin:0">Capítulos</h2>
<form method="get" action="/" style="margin:0;flex:0 0 55%"><select name="ordem" aria-label="Ordenar capítulos"
onchange="this.form.submit()" style="padding:8px">{opcoes_ordem}</select></form></div>{capitulos}
<script>let enviando=false;const f=document.getElementById('f');
f.onsubmit=()=>{{enviando=true;
const fs=[...document.getElementById('arqs').files];
document.getElementById('arqinfo').value=JSON.stringify(fs.map((x,i)=>({{n:x.name,d:x.lastModified||null,i}})));
document.getElementById('st').textContent='⏳ Enviando as páginas...'}};
let mexeu=false;f.addEventListener('input',()=>{{mexeu=true}});f.addEventListener('change',()=>{{mexeu=true}});
if({atualizar})setInterval(()=>{{if(!enviando&&!mexeu)location.reload()}},6000);</script></body></html>"""

PAGINA_LEITOR = """<!doctype html><html lang="pt-br"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{titulo}</title><style>body{{margin:0;background:#000;font-family:sans-serif;color:#eee}}
img{{display:block;width:100%;height:auto}}a{{color:#e94560}}.nav{{display:flex;justify-content:space-between;padding:14px}}
.aviso{{background:#332;color:#fc6;padding:10px 14px;font-size:.9rem}}
form{{margin:0}}button{{width:100%;padding:14px;background:#e94560;color:#fff;border:0;font-size:1rem;margin-top:2px}}
.cinza{{background:#333}}.escuro{{background:#222;color:#f77}}
</style></head><body><div class="nav">{navegacao}</div>
<div id="topo" class="aviso" style="{mostrar_topo}">{topo}</div>
<div id="paginas">{imagens}</div>
<div id="botoes" style="{mostrar_botoes}">
<form id="ffalhas" method="post" action="/refazer/{nome_url}?modo=falhas" style="{mostrar_falhas}"><button id="bfalhas">Tentar de novo as {falhas} páginas com falha</button></form>
<form method="post" action="/refazer/{nome_url}?modo=tudo"><button class="cinza">Refazer o capítulo todo</button></form>
<form method="get" action="/baixar/{nome_url}.cbz"><button class="cinza">Baixar .cbz (ler em outro app)</button></form>
<form method="post" action="/apagar/{nome_url}" onsubmit="return confirm('Apagar este capítulo do celular?')"><button class="escuro">Apagar capítulo</button></form>
</div><div class="nav">{navegacao}</div>
<script>
const ROT={rotulos};
let ativo={ativo};
async function atualizar(){{
  if(!ativo) return;
  try {{
    const r = await fetch('/estado/{nome_url}', {{cache:'no-store'}}); const e = await r.json();
    const box = document.getElementById('paginas');
    for (const p of e.paginas) {{
      if (!p.imgs.length) continue;
      let d = document.getElementById('pg-'+p.k);
      if (d && d.dataset.v == p.v) continue;
      const novo = document.createElement('div'); novo.id='pg-'+p.k; novo.dataset.v=p.v;
      if (p.estado.startsWith('falha')) novo.innerHTML='<div class="aviso">Página '+parseInt(p.k)+': '+ROT[p.estado]+'</div>';
      for (const u of p.imgs) {{ const i=document.createElement('img'); i.loading='lazy'; i.src=u; novo.appendChild(i); }}
      if (d) d.replaceWith(novo); else {{
        let antes=null; for (const c of box.children) if (c.id > novo.id) {{ antes=c; break; }}
        box.insertBefore(novo, antes);
      }}
    }}
    const t=document.getElementById('topo');
    if (e.ativo) {{ t.textContent='⏳ Traduzindo: '+e.feitas+'/'+e.total+' páginas prontas. Pode fechar; continua sozinho.'; }}
    else {{
      ativo=false; t.textContent = e.falhas ? ('Terminou com '+e.falhas+' página(s) com falha.') : '✓ Pronto!';
      document.getElementById('botoes').style.display='';
      document.getElementById('ffalhas').style.display = e.falhas ? '' : 'none';
      document.getElementById('bfalhas').textContent='Tentar de novo as '+e.falhas+' páginas com falha';
    }}
  }} catch(err) {{}}
  if (ativo) setTimeout(atualizar, 4000);
}}
setTimeout(atualizar, 3000);
</script></body></html>"""

DESTINOS = {"pt": "Português", "en": "Inglês", "es": "Espanhol"}
ESTILOS = {"auto": "Automático (igual ao original)", "maiusculas": "TUDO MAIÚSCULO (estilo scan)",
           "normal": "Normal"}
MODOS_SFX = {"auto": "Automático (dicionário; o desconhecido fica original)",
             "traduzir": "Traduzir tudo", "manter": "Nunca mexer no desenho"}

ROTULOS = {"ok": "✓", "sem_texto": "✓ (sem texto)", "falha_ocr": "⚠ falha na leitura",
           "falha_traducao": "⚠ falha na tradução", "pendente": "…"}


WINDOWS_RESERVADOS = {"CON", "PRN", "AUX", "NUL", *(f"COM{i}" for i in range(1, 10)),
                      *(f"LPT{i}" for i in range(1, 10))}


ORDENS = {"auto": "Automática (número do capítulo)", "nome": "Nome do arquivo",
          "data": "Ordem em que adicionei"}


def numero_capitulo(texto: str) -> tuple[str, float] | None:
    """('solo leveling', 12.0) de 'Solo Leveling 12' / 'solo_leveling_cap12.5.cbz'.
    O último número do nome é o do capítulo; o resto identifica a obra."""
    t = re.sub(r"\.(cbz|zip|jpe?g|png|webp|gif|bmp)$", "", texto.strip(), flags=re.I)
    achados = list(re.finditer(r"\d+(?:[.,]\d+)?", t))
    if not achados:
        return None
    m = achados[-1]
    serie = re.sub(r"(?i)\b(cap[ií]tulo|chapter|cap|ch|ep|epis[oó]dio)\.?\s*$", "",
                   re.sub(r"[_\-.]+", " ", t[:m.start()])).strip().lower()
    return serie, float(m.group().replace(",", "."))


def ordenar_capitulos(itens: list[tuple[str, dict]], modo: str = "auto") -> list[str]:
    """itens = (nome, estado). auto: pela obra e número do capítulo (do nome
    ou, se não tiver, do arquivo enviado), sem número pela data; nome: ordem
    natural do nome do arquivo enviado; data: ordem em que foram adicionados."""
    def data(it):
        return float(it[1].get("criado") or 0)

    def arquivo(it):
        return it[1].get("origem") or it[0]

    if modo == "nome":
        chave = lambda it: (ordem_natural(arquivo(it)), data(it))
    elif modo == "data":
        chave = lambda it: (data(it), ordem_natural(it[0]))
    else:
        def chave(it):
            n = numero_capitulo(it[0]) or numero_capitulo(arquivo(it))
            if n is None:
                return (1, "", 0.0, data(it))
            return (0, n[0], n[1], data(it))
    return [n for n, _ in sorted(itens, key=chave)]


class Biblioteca:
    """Capítulos em pastas: orig/ (originais), 001.jpg... e estado.json."""

    def __init__(self, pasta: Path):
        self.pasta = pasta.resolve()
        self.pasta.mkdir(parents=True, exist_ok=True)
        self.trava = threading.Lock()

    def estado(self, nome: str) -> dict:
        return ler_json(self.pasta / nome / "estado.json", {})

    def salvar_estado(self, nome: str, est: dict):
        with self.trava:
            salvar_json(self.pasta / nome / "estado.json", est)

    def nomes(self, modo: str = "data") -> list[str]:
        """Capítulos na ordem escolhida (ORDENS). Antes a ordem era a da
        modificação da pasta, que muda a cada página traduzida: o capítulo
        que terminava por último ia para o topo."""
        caps = [p.name for p in self.pasta.iterdir() if p.is_dir() and (p / "estado.json").exists()]
        return ordenar_capitulos([(n, self.estado(n)) for n in caps], modo)

    def ultimo_criado(self) -> str | None:
        caps = self.nomes("data")
        return caps[-1] if caps else None

    def preferencias(self) -> dict:
        p = ler_json(self.pasta / "preferencias.json", {})
        return p if isinstance(p, dict) else {}

    def salvar_preferencias(self, **valores):
        salvar_json(self.pasta / "preferencias.json", {**self.preferencias(), **valores})

    def pasta_de(self, nome: str) -> Path | None:
        p = (self.pasta / nome).resolve()
        if p.parent != self.pasta or not p.is_dir():
            return None
        return p

    def novo(self, nome: str, paginas: list[tuple[str, bytes]], config: dict) -> str:
        base = re.sub(r"[^\w\- ]", "", nome, flags=re.UNICODE).strip()[:60].rstrip(". ")
        if not base or base.upper().split(".")[0] in WINDOWS_RESERVADOS:
            base = f"capitulo {base}".strip()
        final, n = base, 2
        while (self.pasta / final).exists():
            final = f"{base} ({n})"
            n += 1
        orig = self.pasta / final / "orig"
        orig.mkdir(parents=True)
        est = dict(config, status="fila", paginas={}, criado=time.time(),
                   origem=config.get("origem") or (paginas[0][0] if paginas else ""))
        for i, (_, dados) in enumerate(paginas, 1):
            k = f"{i:03d}" if len(paginas) < 1000 else f"{i:05d}"
            (orig / f"{k}.img").write_bytes(dados)
            est["paginas"][k] = "pendente"
        self.salvar_estado(final, est)
        return final


class Trabalhador(threading.Thread):
    """Processa um capítulo por vez, em segundo plano."""
    BLOCO = 8          # páginas lidas juntas pelo OCR (memória x economia)

    def __init__(self, bib: Biblioteca, args):
        super().__init__(daemon=True)
        self.bib, self.args = bib, args
        self.fila: queue.Queue[str] = queue.Queue()
        self.na_fila: set[str] = set()
        self.cancelar: set[str] = set()
        self.trava = threading.Lock()
        self.motores: dict = {}
        self.atual: tuple[str, int, int] | None = None

    def enfileirar(self, nome: str):
        with self.trava:
            if nome in self.na_fila:
                return
            self.na_fila.add(nome)
        self.cancelar.discard(nome)
        self.fila.put(nome)

    def motor(self, de, para, estilo, sfx=None):
        k = (de, para)
        if k not in self.motores:
            self.motores[k] = Motor(de, para, self.args.fonte, self.args.ocr,
                                    self.args.chave, sfx=getattr(self.args, "sfx", None))
        m = self.motores[k]
        m.estilo = estilo
        # escolha do capítulo; capítulo antigo (sem a opção) usa --sfx/TRADUTOR_SFX
        m.sfx = sfx if sfx in MODOS_SFX else getattr(m, "sfx_padrao", "auto")
        if hasattr(m.leitor, "esgotado"):
            m.leitor.esgotado = False
        return m

    def esquecer_motores(self):
        self.motores.clear()

    def run(self):
        while True:
            nome = self.fila.get()
            with self.trava:
                self.na_fila.discard(nome)
            try:
                self.processar(nome)
            except Exception as e:
                log(f"[!] Erro inesperado no capítulo {nome}: {e!r}")
                est = self.bib.estado(nome)
                if est:
                    est["status"] = "erro"
                    self.bib.salvar_estado(nome, est)
            finally:
                self.atual = None

    def processar(self, nome: str):
        pasta = self.bib.pasta / nome
        est = self.bib.estado(nome)
        if not est or not pasta.is_dir():
            return
        est["status"] = "processando"
        self.bib.salvar_estado(nome, est)
        m = self.motor(est.get("de", "ko"), est.get("para", "pt"), est.get("estilo", "auto"),
                       est.get("sfx"))
        chaves = sorted(est["paginas"])
        pendentes = [k for k in chaves if est["paginas"][k] not in ("ok", "sem_texto")]
        prelidas: set[str] = set()
        prontas: dict[str, Image.Image] = {}
        seguinte: tuple[str, Image.Image] | None = None   # página seguinte já aberta
        em_bloco = getattr(m.leitor, "junta_paginas", False)
        for i, k in enumerate(chaves, 1):
            if nome in self.cancelar or not pasta.is_dir():
                self.cancelar.discard(nome)
                return                                  # capítulo apagado
            if est["paginas"][k] in ("ok", "sem_texto"):
                continue
            if em_bloco and k not in prelidas:
                # nuvem: lê as próximas páginas juntas (bem menos pedidos de OCR)
                bloco = pendentes[pendentes.index(k):pendentes.index(k) + self.BLOCO]
                prelidas.update(bloco)
                validos, imgs = [], []
                for kb in bloco:
                    try:
                        im = abrir_imagem((pasta / "orig" / f"{kb}.img").read_bytes())
                    except OSError:
                        im = None
                    if im is not None:
                        validos.append(kb)
                        imgs.append(im)
                try:
                    prontas = guardar_prontas(validos, m.preler(imgs))
                except Exception as e:
                    log(f"[!] Pré-leitura falhou ({e!r}); lendo página por página.")
                    prontas = {}
                del imgs
            self.atual = (nome, i, len(chaves))
            log(f"[{nome}] página {i}/{len(chaves)}")
            img = prontas.pop(k, None)
            if seguinte is not None and seguinte[0] == k:
                img = seguinte[1]    # a mesma imagem: recebe a metade do balão cortado
            if img is None:
                try:
                    img = abrir_imagem((pasta / "orig" / f"{k}.img").read_bytes())
                except OSError:
                    return                              # apagado no meio
            # a seguinte só entra se também for traduzida agora (senão ficaria
            # com a sua metade antiga e a frase sairia repetida)
            seguinte = None
            if i < len(chaves) and est["paginas"][chaves[i]] not in ("ok", "sem_texto"):
                nk = chaves[i]
                prox = prontas.get(nk)
                if prox is None:
                    try:
                        prox = abrir_imagem((pasta / "orig" / f"{nk}.img").read_bytes())
                    except OSError:
                        prox = None
                if prox is not None:
                    seguinte = (nk, prox)
            if img is None:
                est["paginas"][k] = "falha_ocr"
            else:
                try:
                    res = m.processar(img, seguinte[1] if seguinte else None)
                    salvar_pagina(res.imagem, pasta, k)
                    est["paginas"][k] = res.estado
                except OSError as e:
                    if not pasta.is_dir():
                        return
                    log(f"[!] Página {k}: não consegui salvar ({e}); espaço no aparelho?")
                    est["paginas"][k] = "falha_traducao"
                except Exception as e:
                    log(f"[!] Página {k} deu erro: {e!r}")
                    est["paginas"][k] = "falha_traducao"
            if pasta.is_dir():
                self.bib.salvar_estado(nome, est)
        est["status"] = "pronto"
        _gravar_cache_traducao()
        if pasta.is_dir():
            self.bib.salvar_estado(nome, est)


def porta_livre(porta: int, host: str = "0.0.0.0") -> int:
    for p in range(porta, porta + 20):
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            try:
                s.bind((host, p))
                return p
            except OSError:
                continue
    return porta


def ip_local() -> str:
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def no_termux() -> bool:
    """Termux da Play Store ou do F-Droid (os dois usam o pacote com.termux)."""
    if os.environ.get("TERMUX_VERSION") or os.environ.get("TERMUX_APP__PACKAGE_NAME"):
        return True
    return any("com.termux" in os.environ.get(v, "") for v in ("PREFIX", "HOME"))


_PLATAFORMA: str | None = None


def plataforma() -> str:
    """'termux' (Android), 'ish' (iOS, Alpine emulado), 'ashell' (iOS,
    a-Shell/Pyto: sem subprocess) ou 'pc'."""
    global _PLATAFORMA
    if _PLATAFORMA is not None:
        return _PLATAFORMA
    p = "pc"
    try:
        maq = os.uname().machine if hasattr(os, "uname") else ""
    except Exception:
        maq = ""
    if no_termux():
        p = "termux"
    elif sys.platform == "ios" or maq.startswith(("iPhone", "iPad", "iPod")) \
            or os.environ.get("APPDIR", "").find("a-Shell") >= 0:
        p = "ashell"
    else:
        try:
            if Path("/etc/alpine-release").exists() and \
                    "ish" in Path("/proc/version").read_text(errors="ignore").lower():
                p = "ish"
        except OSError:
            pass
        if p == "pc" and Path("/etc/alpine-release").exists() and \
                os.environ.get("ISH_VERSION"):
            p = "ish"
    _PLATAFORMA = p
    return p


def no_celular() -> bool:
    return plataforma() != "pc"


def tem_subprocess() -> bool:
    """a-Shell (iOS) não deixa criar processos."""
    return plataforma() != "ashell"


def abrir_navegador(url: str) -> bool:
    """Abre o navegador do celular. Não precisa do app Termux:API."""
    if tem_subprocess():
        for cmd in (["termux-open-url", url],
                    ["am", "start", "-a", "android.intent.action.VIEW", "-d", url]):
            if not shutil.which(cmd[0]):
                continue
            try:
                if subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                  timeout=10).returncode == 0:
                    return True
            except (OSError, subprocess.SubprocessError):
                pass
    if plataforma() == "ashell":
        try:                                   # a-Shell: comando 'open'
            if os.system(f"open '{url}'") == 0:
                return True
        except Exception:
            pass
    try:
        import webbrowser
        return bool(webbrowser.open(url))
    except Exception:
        return False


def limpar_cache_ocr(dias: int = 45):
    """Apaga resultados de OCR antigos (o cache não cresce para sempre)."""
    pasta = PASTA_DADOS / "cache_ocr"
    if not pasta.is_dir():
        return
    limite = time.time() - dias * 86400
    for arq in pasta.glob("*.json"):
        try:
            if arq.stat().st_mtime < limite:
                arq.unlink()
        except OSError:
            pass


def cmd_web(args):
    from flask import Flask, abort, jsonify, redirect, request, send_file
    from html import escape
    from urllib.parse import quote

    limpar_cache_ocr()
    bib = Biblioteca(Path(args.biblioteca))
    trab = Trabalhador(bib, args)
    trab.start()
    # capítulos interrompidos (app fechado no meio) continuam sozinhos
    for nome in bib.nomes("data"):
        if bib.estado(nome).get("status") in ("fila", "processando"):
            trab.enfileirar(nome)

    app = Flask(__name__)
    app.config["MAX_CONTENT_LENGTH"] = 800 * 1024 * 1024

    def resumo(est: dict) -> tuple[int, int, int, bool]:
        pags = est.get("paginas", {})
        ativo = est.get("status") in ("fila", "processando")
        feitas = sum(1 for v in pags.values() if v != "pendente")
        falhas = sum(1 for v in pags.values()
                     if v.startswith("falha") or (v == "pendente" and not ativo))
        return feitas, falhas, len(pags), ativo

    def imagens_da_pagina(pasta: Path, nome: str, k: str) -> tuple[list[str], int]:
        principal = pasta / f"{k}.jpg"
        if not principal.exists():
            return [], 0
        partes = [principal] + sorted(pasta.glob(f"{k}-*.jpg"), key=lambda p: chave_arquivo_pagina(p.name))
        v = int(principal.stat().st_mtime * 1000)
        return [f"/img/{quote(nome)}/{p.name}?v={v}" for p in partes], v

    def opcoes_html(itens, escolhido):
        return "".join(f'<option value="{k}"{" selected" if k == escolhido else ""}>{v}</option>'
                       for k, v in itens)

    @app.get("/")
    def inicio():
        itens, trabalhando = [], False
        modo = request.args.get("ordem")
        if modo in ORDENS:
            bib.salvar_preferencias(ordem=modo)
        else:
            modo = bib.preferencias().get("ordem", "auto")
        nomes = bib.nomes(modo)
        u = bib.ultimo_criado()
        ultimo = bib.estado(u) if u else {}      # repete a escolha do último capítulo criado
        opcoes = opcoes_html(NOMES_IDIOMAS.items(), ultimo.get("de", "ko"))
        for nome in nomes:
            est = bib.estado(nome)
            feitas, falhas, total, ativo = resumo(est)
            if ativo:
                trabalhando = True
                rot = "na fila" if est.get("status") == "fila" else "traduzindo"
                info = f'<span class="st pr">{rot} {feitas}/{total}</span>'
            elif est.get("status") == "erro":
                info = '<span class="st er">parou com erro</span>'
            elif falhas:
                info = f'<span class="st er">{falhas} pág. com falha</span>'
            else:
                info = f'<span class="st ok">{total} pág.</span>'
            itens.append(f'<a class="cap" href="/ler/{quote(nome)}"><span>📘 {escape(nome)}</span>{info}</a>')
        tem_chave = args.chave or os.environ.get("OCRSPACE_KEY") or ler_chave_salva()
        precisa_chave = args.ocr != "local" and not tem_chave
        campo = ('<label>Chave do OCR.space (grátis em ocr.space/ocrapi — só na 1ª vez)</label>'
                 '<input name="chave" placeholder="cole sua chave aqui">') if precisa_chave else ""
        return PAGINA_INICIAL.format(
            css=CSS, opcoes=opcoes, campo_chave=campo,
            opcoes_para=opcoes_html(DESTINOS.items(), ultimo.get("para", "pt")),
            opcoes_estilo=opcoes_html(ESTILOS.items(), ultimo.get("estilo", "auto")),
            opcoes_sfx=opcoes_html(MODOS_SFX.items(), ultimo.get("sfx", "auto")),
            opcoes_ordem=opcoes_html(ORDENS.items(), modo),
            opcoes_ordem_paginas=opcoes_html(ORDENS_PAGINAS.items(), "auto"),
            capitulos="".join(itens) or "<p class='st'>Nenhum ainda.</p>",
            atualizar="true" if trabalhando else "false")

    @app.post("/traduzir")
    def traduzir():
        nova = (request.form.get("chave") or "").strip()
        if nova:
            salvar_chave(nova)
            trab.esquecer_motores()
        de = request.form.get("de", "ko")
        if de not in IDIOMAS:
            abort(400)
        # hora do download e ordem de escolha de cada arquivo (o navegador só
        # manda o nome; a página lê File.lastModified e envia junto)
        try:
            info = json.loads(request.form.get("arquivos_info") or "[]")
            datas = {int(x["i"]): x.get("d") for x in info if isinstance(x, dict)}
        except (ValueError, TypeError, KeyError):
            datas = {}
        soltas: list[dict] = []
        de_zip: list[tuple[str, bytes]] = []
        for i, f in enumerate(request.files.getlist("arquivos")):
            dados = f.read()
            nomef = f.filename or ""
            if Path(nomef).suffix.lower() in {".zip", ".cbz"}:
                de_zip += ler_zip(dados)
            elif imagem_valida(dados):
                d = datas.get(i)
                soltas.append({"nome": nomef, "data": int(d) if isinstance(d, (int, float)) else None,
                               "selecao": i, "dados": dados})
        modo_pag = request.form.get("ordem_paginas", "auto")
        soltas, usado = ordenar_paginas(soltas, modo_pag if modo_pag in ORDENS_PAGINAS else "auto")
        paginas = [(a["nome"], a["dados"]) for a in soltas] + de_zip
        # nome do arquivo enviado (o .cbz, ou a 1ª imagem): critério "Nome do arquivo"
        enviados = sorted((f.filename for f in request.files.getlist("arquivos") if f.filename),
                          key=ordem_natural)
        if not paginas:
            return redirect("/")
        para = request.form.get("para", "pt")
        estilo = request.form.get("estilo", "auto")
        sfx = request.form.get("sfx", "auto")
        nome = bib.novo(request.form.get("nome") or f"Capítulo {len(bib.nomes()) + 1}",
                        paginas, {"de": de, "para": para if para in DESTINOS else "pt",
                                  "estilo": estilo if estilo in ESTILOS else "auto",
                                  "sfx": sfx if sfx in MODOS_SFX else "auto",
                                  "origem": enviados[0] if enviados else "",
                                  "ordem_paginas": usado if soltas else "arquivo"})
        trab.enfileirar(nome)
        return redirect(f"/ler/{quote(nome)}")

    @app.get("/ler/<nome>")
    def ler(nome):
        pasta = bib.pasta_de(nome)
        if not pasta:
            abort(404)
        est = bib.estado(nome)
        feitas, falhas, total, ativo = resumo(est)
        blocos = []
        for k, v in sorted(est.get("paginas", {}).items()):
            urls, ver = imagens_da_pagina(pasta, nome, k)
            if not urls:
                continue
            aviso = (f'<div class="aviso">Página {int(k)}: {ROTULOS.get(v, v)}</div>'
                     if v.startswith("falha") else "")
            imgs = "".join(f'<img loading="lazy" src="{u}">' for u in urls)
            blocos.append(f'<div id="pg-{k}" data-v="{ver}">{aviso}{imgs}</div>')
        if ativo:
            topo = f"⏳ Traduzindo: {feitas}/{total} páginas prontas. Pode fechar; continua sozinho."
        elif est.get("status") == "erro":
            topo = "⚠ A tradução parou por um erro. Use 'Tentar de novo'."
        else:
            topo = f"Terminou com {falhas} página(s) com falha." if falhas else ""
        ordem = bib.nomes(bib.preferencias().get("ordem", "auto"))   # mesma ordem da lista
        i = ordem.index(nome) if nome in ordem else -1
        ant = f'<a href="/ler/{quote(ordem[i - 1])}">← {escape(ordem[i - 1])}</a>' if i > 0 else '<a href="/">← Início</a>'
        prox = (f'<a href="/ler/{quote(ordem[i + 1])}">{escape(ordem[i + 1])} →</a>'
                if 0 <= i < len(ordem) - 1 else '<a href="/">Início</a>')
        return PAGINA_LEITOR.format(
            titulo=escape(nome), nome_url=quote(nome), imagens="".join(blocos),
            topo=escape(topo), mostrar_topo="" if topo else "display:none",
            mostrar_botoes="display:none" if ativo else "",
            mostrar_falhas="" if falhas else "display:none", falhas=falhas,
            navegacao=ant + prox, ativo="true" if ativo else "false",
            rotulos=json.dumps(ROTULOS, ensure_ascii=False))

    @app.get("/estado/<nome>")
    def estado(nome):
        pasta = bib.pasta_de(nome)
        if not pasta:
            abort(404)
        est = bib.estado(nome)
        feitas, falhas, total, ativo = resumo(est)
        pags = []
        for k, v in sorted(est.get("paginas", {}).items()):
            urls, ver = imagens_da_pagina(pasta, nome, k)
            pags.append({"k": k, "estado": v, "imgs": urls, "v": ver})
        return jsonify(feitas=feitas, falhas=falhas, total=total, ativo=ativo, paginas=pags)

    @app.post("/refazer/<nome>")
    def refazer(nome):
        if not bib.pasta_de(nome):
            abort(404)
        est = bib.estado(nome)
        if est.get("status") in ("fila", "processando"):
            return redirect(f"/ler/{quote(nome)}")      # já está trabalhando nele
        modo = request.args.get("modo", "falhas")
        for k, v in est.get("paginas", {}).items():
            if modo == "tudo" or v.startswith("falha") or v == "pendente":
                est["paginas"][k] = "pendente"
        est["status"] = "fila"
        bib.salvar_estado(nome, est)
        trab.enfileirar(nome)
        return redirect(f"/ler/{quote(nome)}")

    @app.post("/apagar/<nome>")
    def apagar(nome):
        pasta = bib.pasta_de(nome)
        if not pasta:
            abort(404)
        if trab.atual and trab.atual[0] == nome:
            trab.cancelar.add(nome)                       # para no fim da página atual
        shutil.rmtree(pasta, ignore_errors=True)
        return redirect("/")

    @app.get("/baixar/<nome>.cbz")
    def baixar(nome):
        pasta = bib.pasta_de(nome)
        if not pasta:
            abort(404)
        for velho in pasta.glob("_capitulo*.cbz"):    # limpa downloads antigos
            try:
                if time.time() - velho.stat().st_mtime > 600:
                    velho.unlink()
            except OSError:
                pass
        destino = pasta / f"_capitulo-{int(time.time() * 1000)}.cbz"
        with zipfile.ZipFile(destino, "w", zipfile.ZIP_STORED) as z:
            for arq in sorted(pasta.glob("*.jpg"), key=lambda p: chave_arquivo_pagina(p.name)):
                z.write(arq, arq.name)
        return send_file(destino, as_attachment=True, download_name=f"{nome}.cbz")

    @app.get("/img/<nome>/<arquivo>")
    def img(nome, arquivo):
        pasta = bib.pasta_de(nome)
        if not pasta or not re.fullmatch(r"\d{3,5}(-\d+)?\.jpg", arquivo):
            abort(404)
        arq = pasta / arquivo
        if not arq.is_file():
            abort(404)
        return send_file(arq, max_age=3600)

    if tem_subprocess() and shutil.which("termux-wake-lock"):
        try:   # impede o Android de pausar o Termux com a tela apagada
            subprocess.Popen(["termux-wake-lock"])
            log("[i] termux-wake-lock ativado (pode apagar a tela).")
        except Exception:
            pass
    if plataforma() in ("ish", "ashell"):
        log("[i] iOS: deixe o app aberto (o iOS pausa apps em segundo plano).")
    # no celular: só o próprio aparelho acessa (Wi-Fi público não vê a biblioteca)
    host = args.host or ("127.0.0.1" if no_celular() else "0.0.0.0")
    porta = porta_livre(args.porta, host)
    log("\n" + "=" * 56)
    log(f"  Abra no navegador:  http://127.0.0.1:{porta}")
    if host != "127.0.0.1":
        log(f"  De outro aparelho:  http://{ip_local()}:{porta}  (mesma rede Wi-Fi)")
    else:
        log("  (só este aparelho acessa; para liberar na rede: --host 0.0.0.0)")
    log("=" * 56 + "\n")
    if no_celular():                      # abre a página quando o servidor já estiver no ar
        threading.Timer(1.5, abrir_navegador, args=(f"http://127.0.0.1:{porta}",)).start()
    app.run(host=host, port=porta, threaded=True)


def sistema_bloqueia_pip() -> bool:
    """Python do sistema com PEP 668 (Debian/Ubuntu novos) fora de um venv."""
    if plataforma() in ("termux", "ashell") or sys.platform.startswith("win") \
            or sys.prefix != sys.base_prefix:
        return False
    if plataforma() == "ish":
        return False          # no iSH usamos --break-system-packages se preciso
    try:
        import sysconfig
        return Path(sysconfig.get_paths()["stdlib"], "EXTERNALLY-MANAGED").exists()
    except Exception:
        return False


def _rodar(cmd: list[str]) -> bool:
    log("   $ " + " ".join(cmd))
    if not tem_subprocess():
        if cmd[:3] == [sys.executable, "-m", "pip"]:
            try:                              # a-Shell: pip roda no próprio processo
                import runpy
                velho = sys.argv
                sys.argv = ["pip"] + cmd[3:]
                try:
                    runpy.run_module("pip", run_name="__main__")
                except SystemExit as e:
                    return not e.code
                finally:
                    sys.argv = velho
                return True
            except Exception as e:
                log(f"[!] pip falhou: {e}")
                return False
        try:
            return os.system(" ".join(cmd)) == 0
        except Exception:
            return False
    try:
        return subprocess.call(cmd) == 0
    except (OSError, subprocess.SubprocessError):
        return False


# (módulo importado, pacote do Termux, pacote do pip, pacote do iSH/Alpine)
DEPENDENCIAS = [
    ("numpy", "python-numpy", "numpy", "py3-numpy"),
    ("PIL", "python-pillow", "pillow", "py3-pillow"),
    ("requests", None, "requests", "py3-requests"),
    ("deep_translator", None, "deep-translator", None),
    ("flask", None, "flask", "py3-flask"),
]


def _tem_modulo(modulo: str) -> bool:
    """Testa num Python novo (enxerga o que acabou de ser instalado).
    Sem subprocess (a-Shell): procura no próprio processo."""
    if tem_subprocess():
        try:
            return subprocess.call([sys.executable, "-c", f"import {modulo}"],
                                   stdout=subprocess.DEVNULL,
                                   stderr=subprocess.DEVNULL, timeout=120) == 0
        except (OSError, subprocess.SubprocessError):
            pass
    try:
        import importlib
        import importlib.util
        importlib.invalidate_caches()
        return importlib.util.find_spec(modulo) is not None
    except Exception:
        return False


def cmd_preparar(args):
    """Instala o que o tradutor precisa. No Termux tenta o pkg e, se o pacote
    não existir (o repositório da Play Store pode ter menos pacotes), usa o pip."""
    pip = [sys.executable, "-m", "pip", "install"]
    if sistema_bloqueia_pip():
        log("[!] Este Linux não deixa instalar pacotes no Python do sistema\n"
            "    (Debian 12+/Ubuntu 23.04+). Crie um ambiente virtual antes:\n"
            "      python3 -m venv ~/tradutor-venv\n"
            "      source ~/tradutor-venv/bin/activate\n"
            "    e rode de novo:  python tradutor_manga.py preparar")
        return
    faltando = [d for d in DEPENDENCIAS if not _tem_modulo(d[0])]
    termux = plataforma() == "termux"
    if not faltando and not (termux and not (_tem_modulo("cv2") or _tem_modulo("scipy"))):
        log("✓ Já está tudo instalado.")
        return
    ish = plataforma() == "ish"
    if plataforma() == "ashell":
        log("[i] iOS (a-Shell): numpy e Pillow já vêm no app; instalando o resto pelo pip.")
    if termux and any(d[1] for d in faltando):
        _rodar(["pkg", "update", "-y"])
    if ish:
        log("[i] iOS (iSH): usando o apk (pacotes prontos, sem compilar).")
        _rodar(["apk", "update"])
        _rodar(["apk", "add", "py3-pip"])
        # variável (e não a opção na linha de comando): pip antigo ignora em vez de falhar
        os.environ["PIP_BREAK_SYSTEM_PACKAGES"] = "1"
    compilar_preparado = False
    for modulo, pacote_termux, pacote_pip, pacote_apk in faltando:
        log(f"\n==> {pacote_pip}")
        if termux and pacote_termux and _rodar(["pkg", "install", "-y", pacote_termux]) \
                and _tem_modulo(modulo):
            continue
        if ish and pacote_apk and _rodar(["apk", "add", pacote_apk]) and _tem_modulo(modulo):
            continue
        if termux and pacote_termux and not compilar_preparado:
            # sem o pacote pronto, o pip compila: precisa do compilador e das bibliotecas
            log("[i] Sem pacote pronto no pkg: compilando pelo pip (pode demorar).")
            _rodar(["pkg", "install", "-y", "clang", "make", "pkg-config", "libjpeg-turbo",
                    "libpng", "freetype", "zlib", "libandroid-execinfo"])
            compilar_preparado = True
        _rodar(pip + [pacote_pip])
    if termux and not (_tem_modulo("cv2") or _tem_modulo("scipy")):
        # opcional, mas deixa a parte de imagem ~2-4x mais rápida no celular
        log("\n==> acelerador de imagem (opcional): python-scipy")
        _rodar(["pkg", "install", "-y", "python-scipy"])
    ainda = [d[2] for d in DEPENDENCIAS if not _tem_modulo(d[0])]
    if ainda:
        log("\n[!] Não consegui instalar: " + ", ".join(ainda) +
            "\n    Veja a mensagem de erro acima. Se for falta de espaço ou de internet,"
            "\n    resolva e rode de novo:  python tradutor_manga.py preparar")
    else:
        log("\n✓ Tudo pronto. Próximo passo:  python tradutor_manga.py web")


def cmd_instalar_ocr(args):
    """Instala o EasyOCR (leitura local, sem limite de pedidos)."""
    pip = [sys.executable, "-m", "pip", "install"]
    if sistema_bloqueia_pip():
        log("[!] Este Linux não deixa instalar pacotes no Python do sistema\n"
            "    (Debian 12+/Ubuntu 23.04+). Crie um ambiente virtual antes:\n"
            "      python3 -m venv ~/tradutor-venv\n"
            "      source ~/tradutor-venv/bin/activate\n"
            "      pip install deep-translator pillow numpy flask requests\n"
            "    e rode de novo:  python tradutor_manga.py instalar-ocr")
        return
    if plataforma() in ("ish", "ashell"):
        log("[i] iOS: o PyTorch (necessário para o EasyOCR) não roda no iSH nem no "
            "a-Shell.\n    O tradutor usa a nuvem (OCR.space), que funciona bem no iPhone.")
        return
    if no_termux():
        log("Celular (Termux): usando os pacotes do próprio Termux (PyTorch etc.).")
        log("Isso baixa ~1 GB e pode levar vários minutos.\n")
        _rodar(["pkg", "upgrade", "-y"])
        if not _rodar(["pkg", "install", "-y", "python-torch", "python-torchvision",
                       "python-scipy"]):
            log("[!] Não deu para instalar o PyTorch pelo pkg. O tradutor continua "
                "usando a nuvem (OCR.space).")
            return
        if not _rodar(["pkg", "install", "-y", "opencv-python"]):
            _rodar(["pkg", "install", "-y", "python-opencv-python"])
        _rodar(pip + ["--no-deps", "easyocr"])
        for extra in ("pyyaml", "pyclipper", "python-bidi==0.4.2"):
            _rodar(pip + [extra])                 # opcionais: se falhar, tudo bem
    else:
        log("PC: PyTorch só-CPU (~200 MB; serve para qualquer processador).")
        log("Se tiver placa NVIDIA, prefira o comando do site pytorch.org.\n")
        if not _rodar(pip + ["torch", "torchvision", "--index-url",
                             "https://download.pytorch.org/whl/cpu"]):
            _rodar(pip + ["torch", "torchvision"])
        _rodar(pip + ["easyocr", "opencv-python-headless"])
    log("\nTestando o EasyOCR (na 1ª vez baixa os modelos)...")
    try:
        import importlib
        importlib.invalidate_caches()       # enxerga o que acabou de instalar
        LeitorLocal(args.de)
        log("\n✓ EasyOCR funcionando! Ele passa a ser usado automaticamente "
            "(sem limite de pedidos). Para forçar a nuvem: --ocr nuvem")
    except Exception as e:
        log(f"\n[!] O EasyOCR não carregou: {e}\n"
            "Sem problema: o tradutor continua usando a nuvem (OCR.space).")


# ==========================================================================

def main():
    ap = argparse.ArgumentParser(description=f"Tradutor de mangá/manhwa/manhua v{VERSAO}")
    sub = ap.add_subparsers(dest="cmd", required=True)

    def comuns(p):
        p.add_argument("--fonte", help="caminho de uma fonte .ttf/.otf")
        p.add_argument("--ocr", choices=["auto", "local", "nuvem"], default="auto",
                       help="local = EasyOCR no PC; nuvem = OCR.space (celular)")
        p.add_argument("--chave", help="chave do OCR.space")
        p.add_argument("--sfx", choices=["auto", "traduzir", "manter"], default=None,
                       help="onomatopeias/texto na arte: auto = dicionário, frases "
                            "traduzidas, o resto fica original (padrão); traduzir = tudo; "
                            "manter = nunca mexe")
        p.add_argument("--tradutor", choices=["auto", "deepl"], default=None,
                       help="deepl = DeepL primeiro (chave na variável DEEPL_KEY; grátis: "
                            "500 mil caracteres/mês); se falhar, cai nos grátis")

    t = sub.add_parser("traduzir", help="traduz imagem, pasta, .zip ou .cbz")
    t.add_argument("entrada")
    t.add_argument("--de", choices=IDIOMAS, required=True)
    t.add_argument("--para", default="pt")
    t.add_argument("--saida")
    t.add_argument("--cbz", action="store_true")
    t.add_argument("--estilo", choices=["auto", "maiusculas", "normal"], default="auto")
    comuns(t)
    t.set_defaults(func=cmd_traduzir)

    w = sub.add_parser("web", help="interface para usar no celular")
    w.add_argument("--porta", type=int, default=5000)
    w.add_argument("--host", help="127.0.0.1 = só este aparelho; 0.0.0.0 = rede Wi-Fi "
                                  "(padrão: só o aparelho no Termux, rede no PC)")
    w.add_argument("--biblioteca", default=str(PASTA_DADOS / "biblioteca"))
    comuns(w)
    w.set_defaults(func=cmd_web)

    i = sub.add_parser("instalar-ocr", help="instala o EasyOCR (leitura local sem limite)")
    i.add_argument("--de", choices=IDIOMAS, default="ko",
                   help="idioma para testar/baixar o modelo (padrão: ko)")
    i.set_defaults(func=cmd_instalar_ocr)

    pr = sub.add_parser("preparar", help="instala numpy, Pillow, Flask etc. (1ª vez)")
    pr.set_defaults(func=cmd_preparar)

    c = sub.add_parser("chave", help="salva sua chave do OCR.space")
    c.add_argument("valor")
    c.set_defaults(func=lambda a: (salvar_chave(a.valor),
                                   log(f"Chave salva em {ARQUIVO_CHAVE}")))

    args = ap.parse_args()
    if _FALTA_BASE is not None and args.cmd not in ("preparar", "chave"):
        log(f"[!] Falta uma biblioteca: {_FALTA_BASE.name or _FALTA_BASE}\n"
            "    Rode uma vez:  python tradutor_manga.py preparar")
        sys.exit(1)
    if getattr(args, "tradutor", None):
        os.environ["TRADUTOR_MOTOR"] = args.tradutor
    args.func(args)


if __name__ == "__main__":
    main()
