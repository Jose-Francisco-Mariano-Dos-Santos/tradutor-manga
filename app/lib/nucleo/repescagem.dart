// Repescagem: reler, realçado e ampliado, o texto que a 1ª leitura perdeu ou
// leu como lixo. Porta de `regioes_suspeitas`/`parece_texto`/`realcar_recorte`/
// `leitura_suspeita` do script (lá, medido com OCR real: leitura média de 64%
// para 77%, texto colorido de 0% para ~85%). "Nitidez" piora retícula: não usa.
//
// Aqui só a parte pura (achar trechos, realçar, decidir); ampliar e montar o
// mosaico ficam no isolate (OpenCV), o OCR no ML Kit.
import 'dart:math' as math;
import 'dart:typed_data';

import 'imagem.dart';
import 'letra.dart';
import 'mascara.dart';
import 'modelos.dart';
import 'texto.dart';

typedef Caixa = (int, int, int, int); // x1, y1, x2, y2

/// Confiança abaixo disto = leitura ruim (vai para a repescagem).
const confRuim = 0.4;

/// Mistura de escritas ou poucas letras para o tamanho da caixa = leitura ruim
/// (não depende só da confiança).
bool leituraSuspeita(Linha l, String idioma) {
  final letras = l.texto.runes.where((r) => _alnum(String.fromCharCode(r))).length;
  if (letras == 0) return true;
  final esp = idiomas[idioma]!.letras;
  if (esp.isNotEmpty) {
    final n = RegExp('[$esp]').allMatches(l.texto).length;
    if (n < 0.8 * letras) return true;
    final (larg, alt) = l.vertical ? (l.h, l.w) : (l.w, l.h);
    // CJK: ~1 caractere por "altura" de caixa; suspeito se veio < metade
    return n < 0.5 * larg / math.max(alt, 1);
  }
  // latino: ~1 letra por "altura"; suspeito se veio < 40% disso
  return letras < 0.4 * l.w / math.max(l.h, 1);
}

bool _alnum(String c) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(c);

/// Separa as leituras boas das que precisam ser relidas.
(List<Linha>, List<Linha>) separarLeituras(List<Linha> linhas, String idioma) {
  final boas = <Linha>[], ruins = <Linha>[];
  for (final l in linhas) {
    final ok = textoPlausivel(l.texto, idioma) && l.conf >= confRuim && !leituraSuspeita(l, idioma);
    (ok ? boas : ruins).add(l);
  }
  return (boas, ruins);
}

double _lum(Uint8List p, int j) => p[j] * 0.299 + p[j + 1] * 0.587 + p[j + 2] * 0.114;

/// Percentil (0–100) de valores 0–255 por histograma.
int _percentil(Uint8List v, double q) {
  if (v.isEmpty) return 0;
  final hist = Int32List(256);
  for (final x in v) {
    hist[x]++;
  }
  final alvo = (q / 100 * (v.length - 1)).round();
  var acc = 0;
  for (var i = 0; i < 256; i++) {
    acc += hist[i];
    if (acc > alvo) return i;
  }
  return 255;
}

/// Mediana por canal de uma lista de pixels RGB.
List<int> _medianaCor(List<int> r, List<int> g, List<int> b) {
  int med(List<int> v) => (v..sort())[v.length ~/ 2];
  return [med(r), med(g), med(b)];
}

/// Trechos com cara de texto (traços de alto contraste sobre fundo liso) que
/// a 1ª leitura não cobriu, mais os trechos que ela leu como lixo. O mais
/// suspeito primeiro; no máximo [maximo].
List<Caixa> regioesSuspeitas(Img img, List<Linha> boas, List<Linha> ruins, {int maximo = 12}) {
  final H = img.h, W = img.w;
  final c = W < 900 ? 6 : 8; // página estreita: grade mais fina p/ letra pequena
  final regs = <(int, int, int, int, double)>[];
  for (final l in ruins) {
    final m = math.max(6, l.h ~/ 3);
    regs.add((math.max(0, l.x1 - m), math.max(0, l.y1 - m), math.min(W, l.x2 + m), math.min(H, l.y2 + m), 1e9));
  }
  final hc = H ~/ c, wc = W ~/ c;
  if (hc >= 3 && wc >= 3) {
    final letra = Mascara(wc, hc);
    final p = img.px;
    final cel = Float64List(c * c);
    for (var gy = 0; gy < hc; gy++) {
      for (var gx = 0; gx < wc; gx++) {
        var mx = -1.0, mn = 256.0, k = 0;
        for (var y = gy * c; y < gy * c + c; y++) {
          var j = (y * W + gx * c) * 3;
          for (var x = 0; x < c; x++, j += 3) {
            final v = _lum(p, j);
            cel[k++] = v;
            if (v > mx) mx = v;
            if (v < mn) mn = v;
          }
        }
        if (mx - mn <= 55) continue;
        final meio = (mx + mn) / 2;
        var abaixo = 0;
        for (var i = 0; i < k; i++) {
          if (cel[i] < meio) abaixo++;
        }
        final f = abaixo / k;
        final f2 = math.min(f, 1 - f);
        if (f2 > 0.05 && f2 < 0.45) letra.set(gx, gy);
      }
    }
    final lido = Mascara(wc, hc);
    for (final l in boas) {
      for (var y = math.max(0, l.y1 ~/ c - 1); y < math.min(hc, l.y2 ~/ c + 2); y++) {
        for (var x = math.max(0, l.x1 ~/ c - 1); x < math.min(wc, l.x2 ~/ c + 2); x++) {
          lido.set(x, y);
        }
      }
    }
    final (n, rot) = rotular(dilatar(letra, 1));
    if (n > 1 && n <= 4000) {
      final x1s = Int32List(n)..fillRange(0, n, 1 << 30), y1s = Int32List(n)..fillRange(0, n, 1 << 30);
      final x2s = Int32List(n), y2s = Int32List(n);
      final tot = Int32List(n), nLetra = Int32List(n), nLido = Int32List(n);
      for (var y = 0; y < hc; y++) {
        for (var x = 0; x < wc; x++) {
          final r = rot[y * wc + x];
          if (r == 0) continue;
          tot[r]++;
          if (letra.at(x, y)) {
            nLetra[r]++;
            if (lido.at(x, y)) nLido[r]++;
          }
          if (x < x1s[r]) x1s[r] = x;
          if (y < y1s[r]) y1s[r] = y;
          if (x + 1 > x2s[r]) x2s[r] = x + 1;
          if (y + 1 > y2s[r]) y2s[r] = y + 1;
        }
      }
      for (var r = 1; r < n; r++) {
        final nl = nLetra[r];
        if (nl < 3) continue;
        final y1 = y1s[r] * c, y2 = y2s[r] * c, x1 = x1s[r] * c, x2 = x2s[r] * c;
        final hb = y2 - y1, wb = x2 - x1;
        if (hb < 8 || hb > 500 || wb > 0.95 * W || wb < 10) continue;
        if (nl / tot[r] < 0.3 || nLido[r] > 0.5 * nl) continue;
        if (!_anelLiso(img, x1, y1, x2, y2)) continue;
        final justa = pareceTexto(img, x1, y1, x2, y2);
        if (justa == null) continue; // desenho, não texto: não gasta releitura
        final (jx1, jy1, jx2, jy2) = justa;
        if (_cobertura(boas, jx1, jy1, jx2, jy2) > 0.6) continue;
        final mg = math.max(8, (jy2 - jy1) ~/ 4);
        regs.add((math.max(0, jx1 - mg), math.max(0, jy1 - mg), math.min(W, jx2 + mg), math.min(H, jy2 + mg),
            nl.toDouble()));
      }
    }
  }
  regs.sort((a, b) => b.$5.compareTo(a.$5));
  // trecho marcado duas vezes (leitura ruim + detector) seria relido duas vezes
  // e a fala sairia duplicada: fica só o primeiro
  final finais = <Caixa>[];
  for (final r in regs) {
    final area = math.max(1, (r.$3 - r.$1) * (r.$4 - r.$2));
    final repete = finais.any((f) {
      final ix = math.max(0, math.min(r.$3, f.$3) - math.max(r.$1, f.$1));
      final iy = math.max(0, math.min(r.$4, f.$4) - math.max(r.$2, f.$2));
      return ix * iy > 0.4 * math.min(area, (f.$3 - f.$1) * (f.$4 - f.$2));
    });
    if (!repete) finais.add((r.$1, r.$2, r.$3, r.$4));
    if (finais.length >= maximo) break;
  }
  return finais;
}

/// Fundo em volta liso (balão, caixa, fundo da página): ≥ 60% do anel perto da mediana.
bool _anelLiso(Img img, int x1, int y1, int x2, int y2) {
  const m = 6;
  final a0 = math.max(0, x1 - m), b0 = math.max(0, y1 - m);
  final a1 = math.min(img.w, x2 + m), b1 = math.min(img.h, y2 + m);
  final r = <int>[], g = <int>[], b = <int>[];
  for (var y = b0; y < b1; y++) {
    for (var x = a0; x < a1; x++) {
      if (x >= x1 && x < x2 && y >= y1 && y < y2) continue;
      final j = (y * img.w + x) * 3;
      r.add(img.px[j]);
      g.add(img.px[j + 1]);
      b.add(img.px[j + 2]);
    }
  }
  if (r.length < 20) return false;
  final med = _medianaCor([...r], [...g], [...b]);
  var perto = 0;
  for (var i = 0; i < r.length; i++) {
    final d = math.max((r[i] - med[0]).abs(), math.max((g[i] - med[1]).abs(), (b[i] - med[2]).abs()));
    if (d < 40) perto++;
  }
  return perto >= 0.6 * r.length;
}

/// Fração do trecho já coberta por leituras boas.
double _cobertura(List<Linha> boas, int x1, int y1, int x2, int y2) {
  final w = x2 - x1, h = y2 - y1;
  if (w <= 0 || h <= 0) return 1;
  final cob = Mascara(w, h);
  for (final l in boas) {
    final a0 = math.max(0, l.x1 - x1), b0 = math.max(0, l.y1 - y1);
    final a1 = math.min(w, l.x2 - x1), b1 = math.min(h, l.y2 - y1);
    for (var y = b0; y < b1; y++) {
      cob.d.fillRange(y * w + a0, y * w + math.max(a0, a1), 1);
    }
  }
  return cob.soma / (w * h);
}

/// Texto = várias manchas pequenas de tamanho parecido, em fila. Desenho
/// (cabeça, contorno, rosto) = poucas manchas grandes. Devolve a caixa justa
/// das letras, ou null se não parece texto.
Caixa? pareceTexto(Img img, int x1, int y1, int x2, int y2) {
  const m = 6;
  final a0 = math.max(0, x1 - m), b0 = math.max(0, y1 - m);
  final a1 = math.min(img.w, x2 + m), b1 = math.min(img.h, y2 + m);
  final fr = <int>[], fg = <int>[], fb = <int>[], dr = <int>[], dg = <int>[], db = <int>[];
  for (var y = b0; y < b1; y++) {
    for (var x = a0; x < a1; x++) {
      final j = (y * img.w + x) * 3;
      final dentro = x >= x1 && x < x2 && y >= y1 && y < y2;
      (dentro ? dr : fr).add(img.px[j]);
      (dentro ? dg : fg).add(img.px[j + 1]);
      (dentro ? db : fb).add(img.px[j + 2]);
    }
  }
  if (fr.length < 20 || dr.isEmpty) return null;
  var d = distCor(img, x1, y1, x2, y2, _medianaCor(fr, fg, fb));
  // fundo do balão costuma ser a cor mais comum DENTRO do trecho também
  final d2 = distCor(img, x1, y1, x2, y2, _medianaCor(dr, dg, db));
  if (_percentil(d2, 50) < _percentil(d, 50)) d = d2;
  final lim = math.max(30.0, 0.45 * _percentil(d, 99)); // adapta a texto borrado/claro
  final w = x2 - x1, h = y2 - y1;
  final tinta = Mascara(w, h);
  for (var i = 0; i < d.length; i++) {
    if (d[i] > lim) tinta.d[i] = 1;
  }
  if (tinta.soma < 15) return null;
  final borda = Mascara(w, h);
  for (var x = 0; x < w; x++) {
    borda.set(x, 0);
    borda.set(x, h - 1);
  }
  for (var y = 0; y < h; y++) {
    borda.set(0, y);
    borda.set(w - 1, y);
  }
  final limpa = tinta.menos(propagar(tinta, tinta.e(borda))); // encosta na beira = estrutura
  final (n, rot) = rotular(limpa);
  if (n <= 1 || n > 151) return null;
  final cx1 = Int32List(n)..fillRange(0, n, 1 << 30), cy1 = Int32List(n)..fillRange(0, n, 1 << 30);
  final cx2 = Int32List(n), cy2 = Int32List(n), area = Int32List(n);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final r = rot[y * w + x];
      if (r == 0) continue;
      area[r]++;
      if (x < cx1[r]) cx1[r] = x;
      if (y < cy1[r]) cy1[r] = y;
      if (x + 1 > cx2[r]) cx2[r] = x + 1;
      if (y + 1 > cy2[r]) cy2[r] = y + 1;
    }
  }
  final caixas = [for (var r = 1; r < n; r++) if (area[r] >= 4) r];
  if (caixas.length < 3) return null;
  final hm = mediana([for (final r in caixas) (cy2[r] - cy1[r]).toDouble()]);
  final wm = mediana([for (final r in caixas) (cx2[r] - cx1[r]).toDouble()]);
  final letras = [
    for (final r in caixas)
      if (cy2[r] - cy1[r] <= 3 * hm && cx2[r] - cx1[r] <= 4 * math.max(hm, wm)) r
  ];
  if (letras.length < 4) return null; // rosto desenhado = 2 olhos + boca (3)
  final total = letras.fold<int>(0, (s, r) => s + area[r]);
  if (letras.map((r) => area[r]).reduce(math.max) >= 0.6 * total) return null;
  // letras andam em fila: ≥ 3 manchas na mesma linha ou na mesma coluna (vertical)
  bool emFila(List<double> centros, double tol) =>
      centros.any((ref) => centros.where((v) => (v - ref).abs() <= tol).length >= 3);
  final cy = [for (final r in letras) (cy1[r] + cy2[r]) / 2];
  final cx = [for (final r in letras) (cx1[r] + cx2[r]) / 2];
  if (!emFila(cy, 0.5 * hm) && !emFila(cx, 0.5 * math.max(wm, hm))) return null;
  return (
    x1 + letras.map((r) => cx1[r]).reduce(math.min),
    y1 + letras.map((r) => cy1[r]).reduce(math.min),
    x1 + letras.map((r) => cx2[r]).reduce(math.max),
    y1 + letras.map((r) => cy2[r]).reduce(math.max),
  );
}

/// Recorte como texto preto no branco (distância de cada pixel à cor do fundo
/// = moldura do recorte) + fator de ampliação (2–3x, recorte pequeno amplia mais;
/// lado maior ≤ 1800 px). Serve para texto colorido, branco no preto, pouco
/// contraste e letra pequena. Devolve (cinza w×h, fator).
(Uint8List, double) realcarRecorte(Img img, Caixa caixa, {double fatorMax = 3.0}) {
  final (x1, y1, x2, y2) = caixa;
  final w = x2 - x1, h = y2 - y1;
  final b = math.max(1, math.min(4, math.min(h ~/ 8, w ~/ 8)));
  final r = <int>[], g = <int>[], bl = <int>[];
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (y >= b && y < h - b && x >= b && x < w - b) continue;
      final j = ((y1 + y) * img.w + x1 + x) * 3;
      r.add(img.px[j]);
      g.add(img.px[j + 1]);
      bl.add(img.px[j + 2]);
    }
  }
  final d = distCor(img, x1, y1, x2, y2, _medianaCor(r, g, bl));
  final lim = math.max(30.0, _percentil(d, 99).toDouble());
  final cinza = Uint8List(w * h);
  for (var i = 0; i < d.length; i++) {
    cinza[i] = 255 - math.min(255, (d[i] * 255 / lim).round());
  }
  final menor = math.min(w, h);
  var f = math.min(fatorMax, menor < 60 ? 3.0 : (menor < 120 ? 2.5 : 2.0));
  f = math.max(1.0, math.min(f, 1800 / math.max(w, h)));
  return (cinza, f);
}

/// Junta a releitura de cada trecho à 1ª leitura: só troca o que havia no
/// trecho se a releitura tiver mais texto plausível (> 5% a mais).
/// [relidas]: linhas já em coordenadas da página, uma lista por trecho.
List<Linha> juntarReleitura(List<Linha> linhas, List<Caixa> trechos, List<List<Linha>> relidas, String idioma) {
  var res = linhas; // sem troca nenhuma: a mesma lista (ordem intacta)
  for (var i = 0; i < trechos.length; i++) {
    final (x0, y0, x1, y1) = trechos[i];
    final validas = [
      for (final l in relidas[i])
        if (textoPlausivel(l.texto, idioma) && l.conf >= 0.3) l
    ];
    if (validas.isEmpty) continue;
    bool dentro(Linha l) {
      final (cx, cy) = l.centro;
      return cx >= x0 && cx <= x1 && cy >= y0 && cy <= y1;
    }

    final antigas = res.where(dentro).toList();
    if (pontosLeitura(validas, idioma) <= 1.05 * pontosLeitura(antigas, idioma)) continue;
    res = [...res.where((l) => !dentro(l)), ...validas];
  }
  return res;
}

/// Um trecho relido: caixa na página, mosaico onde está, canto nele e ampliação.
class Trecho {
  final Caixa caixa;
  final int mosaico, esquerda, topo;
  final double fator;
  Trecho(this.caixa, this.mosaico, this.esquerda, this.topo, this.fator);
}

/// Trecho realçado e já ampliado (cinza w×h).
class Pedaco {
  final Caixa caixa;
  final Uint8List cinza;
  final int w, h;
  final double fator;
  Pedaco(this.caixa, this.cinza, this.w, this.h, this.fator);
}

/// Empilha os trechos em mosaicos brancos (RGBA, até [altura] px cada, [vao]
/// px entre eles e na margem): uma chamada do OCR para vários trechos.
(List<(Uint8List, int, int)>, List<Trecho>) montarMosaicos(List<Pedaco> pedacos,
    {int altura = 2400, int vao = 40}) {
  final mosaicos = <(Uint8List, int, int)>[];
  final trechos = <Trecho>[];
  var i = 0;
  while (i < pedacos.length) {
    var alt = 0, larg = 0, j = i;
    while (j < pedacos.length && (j == i || alt + vao + pedacos[j].h <= altura)) {
      alt += (j == i ? 0 : vao) + pedacos[j].h;
      larg = math.max(larg, pedacos[j].w);
      j++;
    }
    larg += 2 * vao;
    final rgba = Uint8List(larg * alt * 4)..fillRange(0, larg * alt * 4, 255);
    var topo = 0;
    for (var k = i; k < j; k++) {
      final p = pedacos[k];
      for (var y = 0; y < p.h; y++) {
        var o = ((topo + y) * larg + vao) * 4;
        for (var x = 0; x < p.w; x++, o += 4) {
          final v = p.cinza[y * p.w + x];
          rgba[o] = v;
          rgba[o + 1] = v;
          rgba[o + 2] = v;
        }
      }
      trechos.add(Trecho(p.caixa, mosaicos.length, vao, topo, p.fator));
      topo += p.h + vao;
    }
    mosaicos.add((rgba, larg, alt));
    i = j;
  }
  return (mosaicos, trechos);
}
