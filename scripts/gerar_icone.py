#!/usr/bin/env python3
"""Desenha o ícone do app: livro aberto com 3 folhas em leque (あ, 한, 中).

Gera, a partir da mesma geometria (tela de 108x108 do ícone adaptável):
  app/android/app/src/main/res/drawable/ic_launcher_{fundo,frente,mono}.xml   vetores
  app/android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml              ícone adaptável
  app/android/app/src/main/res/mipmap-*/ic_launcher.png                       Android 7 (sem adaptável)
  docs/logo.svg, docs/logo.png                                                README

As letras viram contorno (fontTools + Noto Sans CJK Black, licença OFL): o ícone
não depende de fonte instalada. Rodar de novo depois de mudar cores/medidas:
  python3 scripts/gerar_icone.py [caminho/NotoSansCJK-Black.ttc]
"""
import math
import os
import sys

from fontTools.pens.basePen import BasePen
from fontTools.ttLib import TTCollection
from PIL import Image, ImageChops, ImageDraw

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RES = os.path.join(RAIZ, "app/android/app/src/main/res")
FONTE = sys.argv[1] if len(sys.argv) > 1 else "/usr/share/fonts/opentype/noto/NotoSansCJK-Black.ttc"

FUNDO = "#1B1B26"
RETICULA = "#E94560"
DESTAQUE = "#E94560"
PAPEL = "#FAFAF7"
TINTA = "#1A1A22"
BORDA_PAGINA = "#1A1A22"

ESPINHA = (54.0, 75.0)  # onde as folhas giram (lombada)
FOLHA_L, FOLHA_A, CANTO = 21.0, 31.0, 2.6
FOLHAS = [(-42, "あ", -3.2), (42, "한", 3.2), (0, "中", 0)]  # (giro, letra, desvio para fora)  # ordem de desenho: a do meio por cima


# ------------------------------------------------------------------ geometria

def girar(p, graus, centro=ESPINHA):
    a = math.radians(graus)
    x, y = p[0] - centro[0], p[1] - centro[1]
    return (centro[0] + x * math.cos(a) - y * math.sin(a), centro[1] + x * math.sin(a) + y * math.cos(a))


def bezier(p0, p1, p2, p3, n=10):
    return [
        (
            (1 - t) ** 3 * p0[0] + 3 * (1 - t) ** 2 * t * p1[0] + 3 * (1 - t) * t * t * p2[0] + t ** 3 * p3[0],
            (1 - t) ** 3 * p0[1] + 3 * (1 - t) ** 2 * t * p1[1] + 3 * (1 - t) * t * t * p2[1] + t ** 3 * p3[1],
        )
        for t in (i / n for i in range(1, n + 1))
    ]


def retangulo_redondo(x0, y0, x1, y1, r, n=5):
    """Contorno (lista de pontos) de um retângulo com cantos arredondados."""
    pts = []
    for cx, cy, a0 in ((x1 - r, y0 + r, -90), (x1 - r, y1 - r, 0), (x0 + r, y1 - r, 90), (x0 + r, y0 + r, 180)):
        for i in range(n + 1):
            a = math.radians(a0 + 90 * i / n)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def circulo(cx, cy, r, n=14):
    return [(cx + r * math.cos(2 * math.pi * i / n), cy + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


class Achatar(BasePen):
    """Contornos de um glifo como listas de pontos (curvas viram segmentos)."""

    def __init__(self, glyphset):
        super().__init__(glyphset)
        self.contornos, self.atual = [], []

    def _moveTo(self, p):
        self.atual = [p]

    def _lineTo(self, p):
        self.atual.append(p)

    def _curveToOne(self, p1, p2, p3):
        self.atual += bezier(self.atual[-1], p1, p2, p3, 6)

    def _qCurveToOne(self, p1, p2):
        p0 = self.atual[-1]
        c1 = (p0[0] + 2 / 3 * (p1[0] - p0[0]), p0[1] + 2 / 3 * (p1[1] - p0[1]))
        c2 = (p2[0] + 2 / 3 * (p1[0] - p2[0]), p2[1] + 2 / 3 * (p1[1] - p2[1]))
        self.atual += bezier(p0, c1, c2, p2, 6)

    def _closePath(self):
        if len(self.atual) > 2:
            self.contornos.append(self.atual)
        self.atual = []

    _endPath = _closePath


def glifo(fonte, letra, centro, altura, graus):
    gs = fonte.getGlyphSet()
    pen = Achatar(gs)
    gs[fonte.getBestCmap()[ord(letra)]].draw(pen)
    xs = [x for c in pen.contornos for x, _ in c]
    ys = [y for c in pen.contornos for _, y in c]
    gx, gy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    s = altura / max(max(xs) - min(xs), max(ys) - min(ys))
    return [[girar((centro[0] + (x - gx) * s, centro[1] - (y - gy) * s), graus, centro) for x, y in c] for c in pen.contornos]


# ------------------------------------------------------------------ desenho

def desenhar(fonte):
    """(fundo, frente, mono): listas de formas (cor, alfa, contornos; preenchimento par-ímpar)."""
    fundo = [(FUNDO, 1.0, [[(0, 0), (108, 0), (108, 108), (0, 108)]])]
    # retícula: pontos que crescem para o canto de cima à direita
    for i in range(12):
        for j in range(12):
            cx, cy = 6 + i * 9 + (4.5 if j % 2 else 0), 6 + j * 9
            d = math.hypot(cx - 108, cy) / 108
            r = 2.6 * (1 - d)
            if r > 0.45:
                fundo.append((RETICULA, 0.22, [circulo(cx, cy, r)]))

    frente, mono = [], []
    # livro aberto (base): capa na cor de destaque, borda das páginas em papel
    ex, ey = ESPINHA[0], ESPINHA[1] + 5
    for lado in (-1, 1):
        def m(p):
            return (ex + lado * (p[0] - ex), p[1])
        capa = [m(p) for p in [(ex, ey)] + bezier((ex, ey), (ex - 10, ey - 6), (ex - 22, ey - 6), (ex - 31, ey - 3))
                + [(ex - 31, ey + 5)] + bezier((ex - 31, ey + 5), (ex - 22, ey + 2), (ex - 10, ey + 2), (ex, ey + 9))]
        papel = [m(p) for p in [(ex, ey - 2)] + bezier((ex, ey - 2), (ex - 10, ey - 8), (ex - 22, ey - 8), (ex - 30, ey - 5))
                 + [(ex - 30, ey - 2.5)] + bezier((ex - 30, ey - 2.5), (ex - 22, ey - 5.5), (ex - 10, ey - 5.5), (ex, ey + 0.5))]
        frente += [(DESTAQUE, 1.0, [capa]), (PAPEL, 1.0, [papel])]
        mono.append(("#000000", 1.0, [capa]))

    x0, x1 = ESPINHA[0] - FOLHA_L / 2, ESPINHA[0] + FOLHA_L / 2
    y1 = ESPINHA[1] - 1.5
    y0 = y1 - FOLHA_A
    for graus, letra, desvio in FOLHAS:
        borda = [girar(p, graus) for p in retangulo_redondo(x0 - 1.1, y0 - 1.1, x1 + 1.1, y1 + 1.1, CANTO + 1.1)]
        folha = [girar(p, graus) for p in retangulo_redondo(x0, y0, x1, y1, CANTO)]
        # nas folhas de lado a letra vai para a parte que a do meio não cobre
        tam = 14.0 if desvio == 0 else 11.5
        # letra quase em pé (legível): gira só 35% do que a folha gira
        centro = girar((ESPINHA[0] + desvio, y0 + 4 + tam / 2), graus)
        letras = glifo(fonte, letra, centro, tam, graus * 0.35)
        frente += [(BORDA_PAGINA, 1.0, [borda]), (PAPEL, 1.0, [folha]), (TINTA, 1.0, letras)]
        # monocromático: só contorno da folha + letra (o sistema pinta de uma cor só)
        mono += [("#000000", 1.0, [borda, folha]), ("#000000", 1.0, letras)]
    return fundo, frente, mono


# ------------------------------------------------------------------ saída

def caminho(contornos):
    return " ".join("M" + " L".join(f"{x:.2f},{y:.2f}" for x, y in c) + " Z" for c in contornos)


def vetor(formas, nome):
    linhas = ['<?xml version="1.0" encoding="utf-8"?>',
              f'<!-- GERADO por scripts/gerar_icone.py: não editar à mão -->',
              '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
              '    android:width="108dp" android:height="108dp"',
              '    android:viewportWidth="108" android:viewportHeight="108">']
    for cor, alfa, cs in formas:
        linhas.append(f'  <path android:fillColor="{cor}" android:fillAlpha="{alfa:g}" android:fillType="evenOdd"'
                      f' android:pathData="{caminho(cs)}"/>')
    linhas.append("</vector>")
    with open(os.path.join(RES, "drawable", nome), "w") as f:
        f.write("\n".join(linhas) + "\n")


def svg(formas, arquivo, recorte=(0, 0, 108, 108)):
    x, y, w, h = recorte
    corpo = "".join(f'<path fill="{c}" fill-opacity="{a:g}" fill-rule="evenodd" d="{caminho(cs)}"/>' for c, a, cs in formas)
    with open(arquivo, "w") as f:
        f.write(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x} {y} {w} {h}">'
                f'<clipPath id="c"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{w * 0.22:.1f}"/></clipPath>'
                f'<g clip-path="url(#c)">{corpo}</g></svg>\n')


def png(formas, tamanho, recorte=18.0, arredondar=0.22):
    """Rasteriza (4x e reduz). [recorte]: margem da tela de 108 que fica de fora."""
    k = 4
    lado = tamanho * k
    escala = lado / (108 - 2 * recorte)
    img = Image.new("RGBA", (lado, lado), (0, 0, 0, 0))
    for cor, alfa, cs in formas:
        mascara = Image.new("L", (lado, lado), 0)
        for c in cs:  # par-ímpar: cada contorno inverte (furos das letras)
            m = Image.new("L", (lado, lado), 0)
            ImageDraw.Draw(m).polygon([((x - recorte) * escala, (y - recorte) * escala) for x, y in c], fill=255)
            mascara = ImageChops.logical_xor(mascara.convert("1"), m.convert("1")).convert("L")
        r, g, b = (int(cor[i:i + 2], 16) for i in (1, 3, 5))
        camada = Image.new("RGBA", (lado, lado), (r, g, b, 0))
        camada.putalpha(mascara.point(lambda v: int(v * alfa)))
        img = Image.alpha_composite(img, camada)
    canto = Image.new("L", (lado, lado), 0)
    ImageDraw.Draw(canto).rounded_rectangle((0, 0, lado - 1, lado - 1), radius=int(lado * arredondar), fill=255)
    img.putalpha(ImageChops.multiply(img.getchannel("A"), canto))
    return img.resize((tamanho, tamanho), Image.LANCZOS)


def main():
    fonte = TTCollection(FONTE).fonts[0]
    fundo, frente, mono = desenhar(fonte)
    os.makedirs(os.path.join(RES, "drawable"), exist_ok=True)
    vetor(fundo, "ic_launcher_fundo.xml")
    vetor(frente, "ic_launcher_frente.xml")
    vetor(mono, "ic_launcher_mono.xml")
    os.makedirs(os.path.join(RES, "mipmap-anydpi-v26"), exist_ok=True)
    with open(os.path.join(RES, "mipmap-anydpi-v26", "ic_launcher.xml"), "w") as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n'
                '<!-- GERADO por scripts/gerar_icone.py -->\n'
                '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '  <background android:drawable="@drawable/ic_launcher_fundo"/>\n'
                '  <foreground android:drawable="@drawable/ic_launcher_frente"/>\n'
                '  <monochrome android:drawable="@drawable/ic_launcher_mono"/>\n'
                '</adaptive-icon>\n')
    for pasta, t in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
        png(fundo + frente, t).save(os.path.join(RES, f"mipmap-{pasta}", "ic_launcher.png"), optimize=True)
    os.makedirs(os.path.join(RAIZ, "docs"), exist_ok=True)
    svg(fundo + frente, os.path.join(RAIZ, "docs/logo.svg"), (18, 18, 72, 72))
    png(fundo + frente, 512).save(os.path.join(RAIZ, "docs/logo.png"), optimize=True)
    print("ok: ícone gerado (vetores, adaptável, PNGs, docs/logo.svg/png)")


if __name__ == "__main__":
    main()
