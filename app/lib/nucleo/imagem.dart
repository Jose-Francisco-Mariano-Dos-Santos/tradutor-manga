// Análise da imagem: fundo, balões, agrupamento, tinta das letras e limpeza.
// Porta do tradutor_manga.py v3.6 (mesmos limiares), em Dart compilado sobre
// Uint8List. Roda no isolate de trabalho (nunca na thread da interface).
import 'dart:math' as math;
import 'dart:typed_data';

import 'mascara.dart';
import 'modelos.dart';
import 'reconstruir.dart';

/// Imagem RGB 8 bits, linhas contíguas (w*3 bytes por linha).
class Img {
  final int w, h;
  final Uint8List px;
  Img(this.w, this.h, this.px);
  Img.vazia(this.w, this.h) : px = Uint8List(w * h * 3);

  Img recorte(int x0, int y0, int x1, int y1) {
    final r = Img.vazia(x1 - x0, y1 - y0);
    for (var y = y0; y < y1; y++) {
      r.px.setRange((y - y0) * r.w * 3, (y - y0 + 1) * r.w * 3, px, (y * w + x0) * 3);
    }
    return r;
  }

  void colar(Img o, int x0, int y0) {
    for (var y = 0; y < o.h; y++) {
      px.setRange(((y0 + y) * w + x0) * 3, ((y0 + y) * w + x0 + o.w) * 3, o.px, y * o.w * 3);
    }
  }
}

/// Inpaint (OpenCV TELEA no app). Recebe recorte RGB e máscara (0/1) do mesmo tamanho.
typedef FuncInpaint = void Function(Img recorte, Mascara mascara);

FuncInpaint inpaintPadrao = inpaintSimples;

(int, int, int, int) janela((int, int, int, int) c, num mx, num my, int W, int H) => (
      math.max(0, (c.$1 - mx).toInt()),
      math.max(0, (c.$2 - my).toInt()),
      math.min(W, (c.$3 + mx).toInt()),
      math.min(H, (c.$4 + my).toInt()),
    );

Mascara mascaraRetangulos(Iterable<Linha> linhas, int x0, int y0, int x1, int y1, [int m = 0]) {
  final mk = Mascara(x1 - x0, y1 - y0);
  for (final l in linhas) {
    final a = math.max(0, l.x1 - m - x0), b = math.max(0, l.y1 - m - y0);
    final c = math.min(x1 - x0, l.x2 + m - x0), d = math.min(y1 - y0, l.y2 + m - y0);
    for (var y = b; y < d; y++) {
      mk.d.fillRange(y * mk.w + a, y * mk.w + math.max(a, c), 1);
    }
  }
  return mk;
}

Mascara pertoDosTextos(Iterable<Linha> linhas, int x0, int y0, int x1, int y1) {
  final m = Mascara(x1 - x0, y1 - y0);
  for (final l in linhas) {
    final e = (l.altura * 0.45).toInt() + 3;
    final a = math.max(0, l.x1 - e - x0), b = math.max(0, l.y1 - e - y0);
    final c = math.min(x1 - x0, l.x2 + e - x0), d = math.min(y1 - y0, l.y2 + e - y0);
    for (var y = b; y < d; y++) {
      if (a < c) m.d.fillRange(y * m.w + a, y * m.w + c, 1);
    }
  }
  return m;
}

/// Maior diferença por canal entre cada pixel da janela e uma cor.
Uint8List distCor(Img img, int x0, int y0, int x1, int y1, List<int> cor) {
  final w = x1 - x0, h = y1 - y0;
  final out = Uint8List(w * h);
  final c0 = cor[0], c1 = cor[1], c2 = cor[2];
  final p = img.px;
  for (var y = 0; y < h; y++) {
    var j = ((y0 + y) * img.w + x0) * 3;
    final b = y * w;
    for (var x = 0; x < w; x++, j += 3) {
      var d = (p[j] - c0).abs();
      final d1 = (p[j + 1] - c1).abs();
      final d2 = (p[j + 2] - c2).abs();
      if (d1 > d) d = d1;
      if (d2 > d) d = d2;
      out[b + x] = d;
    }
  }
  return out;
}

Mascara limiar(Uint8List dist, int w, int h, int tol, {bool acima = false}) {
  final m = Mascara(w, h);
  for (var i = 0; i < dist.length; i++) {
    m.d[i] = (acima ? dist[i] > tol : dist[i] <= tol) ? 1 : 0;
  }
  return m;
}

/// Mediana por canal (histograma: O(N)) dos pixels da janela onde sel != 0
/// (sel null = todos). Devolve [r,g,b] e a contagem.
(List<int>, int) medianaCor(Img img, int x0, int y0, int x1, int y1, [Mascara? sel]) {
  final hist = List.generate(3, (_) => Int32List(256));
  var n = 0;
  final w = x1 - x0;
  for (var y = y0; y < y1; y++) {
    var j = (y * img.w + x0) * 3;
    for (var x = 0; x < w; x++, j += 3) {
      if (sel != null && sel.d[(y - y0) * w + x] == 0) continue;
      hist[0][img.px[j]]++;
      hist[1][img.px[j + 1]]++;
      hist[2][img.px[j + 2]]++;
      n++;
    }
  }
  return ([for (final hc in hist) _medianaHist(hc, n)], n);
}

int _medianaHist(Int32List h, int n) {
  if (n == 0) return 255;
  final alvo = (n - 1) ~/ 2;
  var acc = 0;
  for (var v = 0; v < 256; v++) {
    acc += h[v];
    if (acc > alvo) return v;
  }
  return 255;
}

double lum(List<int> c) => 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2];
bool corParecida(List<int> a, List<int> b, [int tol = 40]) =>
    (a[0] - b[0]).abs() <= tol && (a[1] - b[1]).abs() <= tol && (a[2] - b[2]).abs() <= tol;

// ---------------------------------------------------------------- fundo

(bool, List<int>) analisarFundo(Img img, Linha l, List<Linha> todas) {
  final r = _anel(img, l, todas, math.max(4, l.altura ~/ 2));
  if (!r.$1) {
    final r2 = _anel(img, l, todas, math.max(3, l.altura ~/ 5));
    if (r2.$1) return r2;
  }
  return r;
}

(bool, List<int>) _anel(Img img, Linha l, List<Linha> todas, int e) {
  final (x0, y0, x1, y1) = janela((l.x1, l.y1, l.x2, l.y2), e, e, img.w, img.h);
  if (x1 <= x0 || y1 <= y0) return (false, [255, 255, 255]);
  final textos = mascaraRetangulos(
      todas.where((o) => o.x2 > x0 && o.x1 < x1 && o.y2 > y0 && o.y1 < y1), x0, y0, x1, y1, 1);
  var sel = textos.nao();
  if (sel.soma < 20) sel = Mascara(x1 - x0, y1 - y0)..d.fillRange(0, (x1 - x0) * (y1 - y0), 1);
  final (cor, n) = medianaCor(img, x0, y0, x1, y1, sel);
  final dist = distCor(img, x0, y0, x1, y1, cor);
  var perto = 0;
  for (var i = 0; i < dist.length; i++) {
    if (sel.d[i] != 0 && dist[i] < 40) perto++;
  }
  return (perto >= 0.78 * n, cor);
}

/// Retângulos "perto do texto" (caixa da linha + 0.45 x altura + 3 px), na janela.
List<(int, int, int, int)> retangulosPerto(Iterable<Linha> linhas, int x0, int y0, int x1, int y1) {
  final out = <(int, int, int, int)>[];
  for (final l in linhas) {
    final e = (l.altura * 0.45).toInt() + 3;
    final a = math.max(0, l.x1 - e - x0), b = math.max(0, l.y1 - e - y0);
    final c = math.min(x1 - x0, l.x2 + e - x0), d = math.min(y1 - y0, l.y2 + e - y0);
    if (a < c && b < d) out.add((a, b, c, d));
  }
  return out;
}

/// Traços ligados a algo FORA da área do texto (borda do balão, desenho).
/// Fora de 'perto' toda tinta já é semente e um caminho que sai de 'perto'
/// sai pela beirada (+1 px) do aglomerado de onde partiu. Então a conta é
/// feita por aglomerado de retângulos, só no recorte dele — resultado
/// idêntico à conta na janela inteira, com uma fração do trabalho.
Mascara estrutura(Mascara tinta, List<(int, int, int, int)> perto) {
  final out = tinta.copia();
  final n = perto.length;
  if (n == 0) return out;
  final pai = List.generate(n, (i) => i);
  int raiz(int i) {
    while (pai[i] != i) {
      pai[i] = pai[pai[i]];
      i = pai[i];
    }
    return i;
  }

  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      final a = perto[i], b = perto[j];
      // encostam (inclusive na diagonal) = mesmo aglomerado
      if (a.$1 <= b.$3 && b.$1 <= a.$3 && a.$2 <= b.$4 && b.$2 <= a.$4) pai[raiz(i)] = raiz(j);
    }
  }
  final grupos = <int, List<(int, int, int, int)>>{};
  for (var i = 0; i < n; i++) {
    grupos.putIfAbsent(raiz(i), () => []).add(perto[i]);
  }
  for (final rs in grupos.values) {
    final x0 = math.max(0, rs.map((r) => r.$1).reduce(math.min) - 1);
    final y0 = math.max(0, rs.map((r) => r.$2).reduce(math.min) - 1);
    final x1 = math.min(tinta.w, rs.map((r) => r.$3).reduce(math.max) + 1);
    final y1 = math.min(tinta.h, rs.map((r) => r.$4).reduce(math.max) + 1);
    final w = x1 - x0;
    final meu = Mascara(w, y1 - y0);
    for (final (a, b, c, d) in rs) {
      for (var y = b; y < d; y++) {
        meu.d.fillRange((y - y0) * w + a - x0, (y - y0) * w + c - x0, 1);
      }
    }
    final t = tinta.recorte(x0, y0, x1, y1);
    final r = propagar(t, t.menos(meu));
    for (var i = 0; i < meu.d.length; i++) {
      if (meu.d[i] != 0) out.d[(y0 + i ~/ w) * out.w + x0 + i % w] = r.d[i];
    }
  }
  return out;
}

const vazou = 'vazou';

/// Distância de cor (maior diferença por canal, como [distCor]) de uma janela
/// da página, calculada só no pixel pedido: a inundação visita a região e a
/// borda dela, não a janela inteira.
class _Dist {
  final Img img;
  final int c0, c1, c2;
  final int x0, y0, w, h;
  _Dist(this.img, List<int> cor, this.x0, this.y0, this.w, this.h)
      : c0 = cor[0],
        c1 = cor[1],
        c2 = cor[2];

  /// Distância no pixel (x, y) da janela.
  int at(int x, int y) {
    final p = img.px, j = ((y0 + y) * img.w + x0 + x) * 3;
    var d = (p[j] - c0).abs();
    final d1 = (p[j + 1] - c1).abs(), d2 = (p[j + 2] - c2).abs();
    if (d1 > d) d = d1;
    if (d2 > d) d = d2;
    return d;
  }
}

/// Passagens pelas letras, calculadas por aglomerado de texto só quando a
/// inundação encosta nele (o resto da janela nunca é tocado). Mesmo resultado
/// da conta na janela inteira: a [estrutura] já é feita por aglomerado e os
/// aglomerados não se tocam.
class _Pass {
  final _Dist dist;
  final int x0, y0, w, h, tol;
  final _aglos = <_Aglo>[];
  var _u0 = 1 << 30, _v0 = 1 << 30, _u1 = -1, _v1 = -1; // caixa de todos

  _Pass(this.dist, this.x0, this.y0, this.w, this.h, this.tol, List<Linha> dentro) {
    final rects = <(int, int, int, int)>[];
    final dono = <Linha>[];
    for (final l in dentro) {
      final r = retangulosPerto([l], x0, y0, x0 + w, y0 + h);
      if (r.isEmpty) continue;
      rects.add(r.single);
      dono.add(l);
    }
    final n = rects.length;
    final pai = List.generate(n, (i) => i);
    int raiz(int i) {
      while (pai[i] != i) {
        pai[i] = pai[pai[i]];
        i = pai[i];
      }
      return i;
    }

    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        final a = rects[i], b = rects[j];
        // encostam (inclusive na diagonal) = mesmo aglomerado (como na estrutura)
        if (a.$1 <= b.$3 && b.$1 <= a.$3 && a.$2 <= b.$4 && b.$2 <= a.$4) pai[raiz(i)] = raiz(j);
      }
    }
    final grupos = <int, List<int>>{};
    for (var i = 0; i < n; i++) {
      grupos.putIfAbsent(raiz(i), () => []).add(i);
    }
    for (final idx in grupos.values) {
      final ag = _Aglo([for (final i in idx) rects[i]], [for (final i in idx) dono[i]]);
      _aglos.add(ag);
      _u0 = math.min(_u0, ag.a0);
      _v0 = math.min(_v0, ag.b0);
      _u1 = math.max(_u1, ag.a1);
      _v1 = math.max(_v1, ag.b1);
    }
  }

  bool at(int x, int y) {
    if (x < _u0 || y < _v0 || x >= _u1 || y >= _v1) return false;
    for (final ag in _aglos) {
      if (x >= ag.a0 && y >= ag.b0 && x < ag.a1 && y < ag.b1) {
        final m = ag.pass ??= _calcular(ag);
        return m.d[(y - ag.b0) * m.w + x - ag.a0] != 0;
      }
    }
    return false;
  }

  /// Linhas do aglomerado menos os traços de tinta ligados a algo fora dele.
  Mascara _calcular(_Aglo ag) {
    final cx0 = math.max(0, ag.a0 - 1), cy0 = math.max(0, ag.b0 - 1);
    final cx1 = math.min(w, ag.a1 + 1), cy1 = math.min(h, ag.b1 + 1);
    final cw = cx1 - cx0, ch = cy1 - cy0;
    final t = Mascara(cw, ch), meu = Mascara(cw, ch);
    final ox = x0 - dist.x0 + cx0, oy = y0 - dist.y0 + cy0;
    for (var y = 0; y < ch; y++) {
      for (var x = 0; x < cw; x++) {
        t.d[y * cw + x] = dist.at(ox + x, oy + y) > tol ? 1 : 0;
      }
    }
    for (final (a, b, c, d) in ag.rects) {
      for (var y = b; y < d; y++) {
        meu.d.fillRange((y - cy0) * cw + a - cx0, (y - cy0) * cw + c - cx0, 1);
      }
    }
    final ligado = propagar(t, t.menos(meu));
    final pw = ag.a1 - ag.a0, out = Mascara(pw, ag.b1 - ag.b0);
    for (final l in ag.linhas) {
      final a = math.max(0, l.x1 - x0), b = math.max(0, l.y1 - y0);
      final c = math.min(w, l.x2 - x0), d = math.min(h, l.y2 - y0);
      for (var y = b; y < d; y++) {
        for (var x = a; x < c; x++) {
          if (ligado.d[(y - cy0) * cw + x - cx0] == 0) out.d[(y - ag.b0) * pw + x - ag.a0] = 1;
        }
      }
    }
    return out;
  }
}

class _Aglo {
  final List<(int, int, int, int)> rects;
  final List<Linha> linhas;
  late final int a0, b0, a1, b1;
  Mascara? pass;
  _Aglo(this.rects, this.linhas) {
    a0 = rects.map((r) => r.$1).reduce(math.min);
    b0 = rects.map((r) => r.$2).reduce(math.min);
    a1 = rects.map((r) => r.$3).reduce(math.max);
    b1 = rects.map((r) => r.$4).reduce(math.max);
  }
}

/// Inundação lendo a distância direto (sem montar a máscara 'ok' inteira).
/// soFechada: devolve null assim que encostar na beirada (região aberta).
Mascara? _inundarNucleo(_Dist dist, int x0, int y0, int w, int h, int tol, _Pass pass, List<int> sementes,
    bool soFechada) {
  final reg = Mascara(w, h), r = reg.d;
  final ox = x0 - dist.x0, oy = y0 - dist.y0;
  bool ok(int x, int y) => dist.at(ox + x, oy + y) <= tol || pass.at(x, y);
  final pilha = <int>[...sementes];
  while (pilha.isNotEmpty) {
    final i = pilha.removeLast();
    if (r[i] != 0) continue;
    final y = i ~/ w, base = y * w;
    var a = i - base, b = a;
    while (a > 0 && r[base + a - 1] == 0 && ok(a - 1, y)) {
      a--;
    }
    while (b < w - 1 && r[base + b + 1] == 0 && ok(b + 1, y)) {
      b++;
    }
    if (soFechada && (a == 0 || b == w - 1 || y == 0 || y == h - 1)) return null;
    r.fillRange(base + a, base + b + 1, 1);
    for (var k = 0; k < 2; k++) {
      final yy = k == 0 ? y - 1 : y + 1;
      if (yy < 0 || yy >= h) continue;
      final bb = yy * w;
      var dentro = false;
      for (var x = a; x <= b; x++) {
        final pode = r[bb + x] == 0 && ok(x, yy);
        if (pode && !dentro) pilha.add(bb + x);
        dentro = pode;
      }
    }
  }
  return reg;
}

/// Balde de tinta a partir das sementes, atravessando as letras mas não a
/// borda do balão. soFechada: devolve [vazou] assim que encostar na beirada.
Object? inundar(Img img, int x0, int y0, int x1, int y1, List<(double, double)> sementes, List<int> cor,
    List<Linha> passaveis,
    {int tol = 48, bool soFechada = false}) {
  final w = x1 - x0, h = y1 - y0;
  return _inundarEm(_Dist(img, cor, x0, y0, w, h), x0, y0, w, h, sementes, passaveis,
      tol, soFechada);
}

Object? _inundarEm(_Dist dist, int x0, int y0, int w, int h, List<(double, double)> sementes, List<Linha> passaveis,
    int tol, bool soFechada) {
  final dentro = passaveis.where((l) => l.x2 > x0 && l.x1 < x0 + w && l.y2 > y0 && l.y1 < y0 + h).toList();
  final pass = _Pass(dist, x0, y0, w, h, tol, dentro);
  final sem = <int>[];
  for (final (sx, sy) in sementes) {
    final px = (sx - x0).toInt(), py = (sy - y0).toInt();
    if (px < 0 || px >= w || py < 0 || py >= h) continue;
    if (pass.at(px, py) || dist.at(x0 - dist.x0 + px, y0 - dist.y0 + py) <= tol) sem.add(py * w + px);
  }
  if (sem.isEmpty) return null;
  return _inundarNucleo(dist, x0, y0, w, h, tol, pass, sem, soFechada) ?? vazou;
}

/// Balão de verdade só tem furos nas letras; retícula tem pontinhos por todo lado.
bool furosEspalhados(Mascara furos, Mascara cheio, [int c = 16]) {
  final cx = cheio.caixa();
  if (cx == null || furos.soma < 0.02 * cheio.soma) return false;
  final (x0, y0, x1, y1) = cx;
  final gh = (y1 - y0) ~/ c, gw = (x1 - x0) ~/ c;
  if (gh < 4 || gw < 4) return false;
  final f = Uint8List(gh * gw), dentro = Uint8List(gh * gw)..fillRange(0, gh * gw, 1);
  for (var y = 0; y < gh * c; y++) {
    for (var x = 0; x < gw * c; x++) {
      final i = (y0 + y) * cheio.w + x0 + x, k = (y ~/ c) * gw + x ~/ c;
      if (furos.d[i] != 0) f[k] = 1;
      if (cheio.d[i] == 0) dentro[k] = 0;
    }
  }
  var quadrantes = 0;
  for (final (ya, yb) in [(0, gh ~/ 2), (gh ~/ 2, gh)]) {
    for (final (xa, xb) in [(0, gw ~/ 2), (gw ~/ 2, gw)]) {
      var nd = 0, nf = 0;
      for (var y = ya; y < yb; y++) {
        for (var x = xa; x < xb; x++) {
          if (dentro[y * gw + x] != 0) {
            nd++;
            if (f[y * gw + x] != 0) nf++;
          }
        }
      }
      if (nd >= 3 && nf > 0.3 * nd) quadrantes++;
    }
  }
  return quadrantes >= 3;
}

Regiao? detectarBalao(Img img, Linha l, List<Linha> passaveis, List<int> cor) {
  final h = l.altura;
  final c = l.centro;
  final caixa = (l.x1, l.y1, l.x2, l.y2);
  // distância de cor por tamanho de janela, calculada só quando precisa
  final dists = <int, _Dist>{};
  for (final tol in const [48, 22, 11]) {
    for (final fator in const [1, 3]) {
      final m = math.min(math.max(6 * h, 70) * fator, 900);
      final (x0, y0, x1, y1) = janela(caixa, m, m, img.w, img.h);
      final dist = dists.putIfAbsent(fator, () => _Dist(img, cor, x0, y0, x1 - x0, y1 - y0));
      final reg = _inundarEm(dist, x0, y0, x1 - x0, y1 - y0, [c], passaveis, tol, true);
      if (reg == null) break;
      if (reg is Mascara) {
        // contas só no retângulo da região (+1 px): o resto da janela é fora
        final cx = reg.caixa()!;
        final c0 = math.max(0, cx.$1 - 1), d0 = math.max(0, cx.$2 - 1);
        final c1 = math.min(reg.w, cx.$3 + 1), d1 = math.min(reg.h, cx.$4 + 1);
        final rr = reg.recorte(c0, d0, c1, d1);
        final cheio = preencherBuracos(rr);
        if (cheio.soma < 1.3 * l.w * l.h) break;
        final ax0 = x0 + c0, ay0 = y0 + d0, ax1 = x0 + c1, ay1 = y0 + d1;
        final perto = pertoDosTextos(
            passaveis.where((o) => o.x2 > x0 && o.x1 < x1 && o.y2 > y0 && o.y1 < y1), ax0, ay0, ax1, ay1);
        if (furosEspalhados(cheio.menos(rr).menos(perto), cheio)) break;
        // a região volta no tamanho da janela (a limpeza usa a janela em volta)
        final area = Mascara(reg.w, reg.h);
        for (var y = 0; y < cheio.h; y++) {
          area.d.setRange((d0 + y) * reg.w + c0, (d0 + y) * reg.w + c1, cheio.d, y * cheio.w);
        }
        return Regiao(x0, y0, area, reg, true);
      }
    }
  }
  return null;
}

List<List<Linha>> agruparProximas(List<Linha> linhas, [double folga = 1.0]) {
  final n = linhas.length;
  final pai = List.generate(n, (i) => i);
  int raiz(int i) {
    while (pai[i] != i) {
      pai[i] = pai[pai[i]];
      i = pai[i];
    }
    return i;
  }

  for (var i = 0; i < n; i++) {
    final a = linhas[i];
    for (var j = i + 1; j < n; j++) {
      final b = linhas[j];
      final ref = math.min(a.altura, b.altura);
      final dx = math.max(0, math.max(a.x1, b.x1) - math.min(a.x2, b.x2));
      final dy = math.max(0, math.max(a.y1, b.y1) - math.min(a.y2, b.y2));
      bool junta;
      if (a.vertical && b.vertical) {
        junta = dx < 0.9 * ref * folga && dy < 0.6 * ref;
      } else {
        final sobX = math.min(a.x2, b.x2) - math.max(a.x1, b.x1);
        junta = dy < 1.3 * ref * folga &&
            dx == 0 &&
            sobX > -0.3 * ref &&
            (a.altura - b.altura).abs() < 0.6 * math.max(a.altura, b.altura);
      }
      if (junta) pai[raiz(i)] = raiz(j);
    }
  }
  final grupos = <int, List<Linha>>{};
  for (var i = 0; i < n; i++) {
    grupos.putIfAbsent(raiz(i), () => []).add(linhas[i]);
  }
  return grupos.values.toList();
}

/// Balões colados (formato de 8): cada texto fica com a parte mais perto.
List<Regiao> dividirRegiao(Regiao reg, List<List<Linha>> clusters) {
  final w = reg.area.w, h = reg.area.h;
  final dono = Uint8List(w * h);
  final melhor = Float64List(w * h)..fillRange(0, w * h, double.infinity);
  for (var k = 0; k < clusters.length; k++) {
    final cl = clusters[k];
    final bx1 = cl.map((l) => l.x1).reduce(math.min) - reg.x0;
    final by1 = cl.map((l) => l.y1).reduce(math.min) - reg.y0;
    final bx2 = cl.map((l) => l.x2).reduce(math.max) - reg.x0;
    final by2 = cl.map((l) => l.y2).reduce(math.max) - reg.y0;
    for (var y = 0; y < h; y++) {
      final dy = math.max(math.max(by1 - y, 0), y - by2);
      for (var x = 0; x < w; x++) {
        final dx = math.max(math.max(bx1 - x, 0), x - bx2);
        final d = (dx * dx + dy * dy).toDouble();
        if (d < melhor[y * w + x]) {
          melhor[y * w + x] = d;
          dono[y * w + x] = k;
        }
      }
    }
  }
  return [
    for (var k = 0; k < clusters.length; k++)
      Regiao(reg.x0, reg.y0, _so(reg.area, dono, k), reg.fundo == null ? null : _so(reg.fundo!, dono, k), true)
  ];
}

Mascara _so(Mascara m, Uint8List dono, int k) {
  final r = Mascara(m.w, m.h);
  for (var i = 0; i < m.d.length; i++) {
    r.d[i] = (m.d[i] != 0 && dono[i] == k) ? 1 : 0;
  }
  return r;
}

/// Linhas vizinhas de um mesmo bloco de narração: colunas encostadas e
/// alinhadas no topo (vertical) ou linhas seguidas alinhadas à esquerda ou
/// no centro (horizontal).
bool vizinhasAlinhadas(Linha a, Linha b) {
  final ref = math.min(a.altura, b.altura);
  if (a.vertical && b.vertical) {
    final dx = math.max(0, math.max(a.x1, b.x1) - math.min(a.x2, b.x2));
    final sobY = math.min(a.y2, b.y2) - math.max(a.y1, b.y1);
    return dx < 0.9 * ref && (a.y1 - b.y1).abs() < 0.6 * ref && sobY > 0;
  }
  if (a.vertical || b.vertical) return false;
  final dy = math.max(0, math.max(a.y1, b.y1) - math.min(a.y2, b.y2));
  final sobX = math.min(a.x2, b.x2) - math.max(a.x1, b.x1);
  final alinhadas = (a.x1 - b.x1).abs() < 0.6 * ref || (a.centro.$1 - b.centro.$1).abs() < 0.6 * ref;
  return dy < 1.3 * ref && sobX > 0 && alinhadas && (a.altura - b.altura).abs() < 0.4 * math.max(a.altura, b.altura);
}

/// Narração fora de balão cortada em pedaços: uma coluna sobre um trecho
/// liso do desenho (capa clara) virava "balão" sozinha e as vizinhas
/// ficavam em outro grupo — cada pedaço traduzido sem o resto da frase.
/// Junta grupos com linhas [vizinhasAlinhadas], desde que pelo menos um
/// esteja fora de balão (dois balões nunca se juntam). O resultado fica
/// fora de balão (área recalculada).
List<Grupo> juntarColunasAlinhadas(List<Grupo> grupos) {
  final gs = [...grupos];
  var mudou = true;
  while (mudou) {
    mudou = false;
    for (var i = 0; i < gs.length && !mudou; i++) {
      for (var j = i + 1; j < gs.length && !mudou; j++) {
        final a = gs[i], b = gs[j];
        if (a.tipo == 'balao' && b.tipo == 'balao') continue;
        if (!a.linhas.any((la) => b.linhas.any((lb) => vizinhasAlinhadas(la, lb)))) continue;
        final fora = a.tipo == 'balao' ? b : a;
        gs[i] = Grupo([...a.linhas, ...b.linhas], fora.tipo, fora.cor);
        gs.removeAt(j);
        mudou = true;
      }
    }
  }
  return gs;
}

List<Grupo> agrupar(Img img, List<Linha> linhas) {
  final W = img.w, H = img.h;
  final infos = [for (final l in linhas) analisarFundo(img, l, linhas)];
  final dono = List.filled(linhas.length, -1);
  final regioes = <Regiao>[];
  final ordem = List.generate(linhas.length, (i) => i)
    ..sort((a, b) => linhas[a].y1 != linhas[b].y1 ? linhas[a].y1.compareTo(linhas[b].y1) : linhas[a].x1.compareTo(linhas[b].x1));
  for (final i in ordem) {
    if (dono[i] >= 0 || !infos[i].$1) continue;
    final cor = infos[i].$2;
    final passaveis = [
      for (var j = 0; j < linhas.length; j++)
        if (infos[j].$1 && corParecida(infos[j].$2, cor)) linhas[j]
    ];
    final reg = detectarBalao(img, linhas[i], passaveis, cor);
    if (reg == null) continue;
    final membros = <int>[];
    for (var j = 0; j < linhas.length; j++) {
      if (dono[j] >= 0 || !infos[j].$1) continue;
      final (cx, cy) = linhas[j].centro;
      final px = (cx - reg.x0).toInt(), py = (cy - reg.y0).toInt();
      if (px >= 0 && py >= 0 && px < reg.area.w && py < reg.area.h && reg.area.at(px, py)) membros.add(j);
    }
    if (!membros.contains(i)) continue;
    final bx1 = membros.map((j) => linhas[j].x1).reduce(math.min);
    final by1 = membros.map((j) => linhas[j].y1).reduce(math.min);
    final bx2 = membros.map((j) => linhas[j].x2).reduce(math.max);
    final by2 = membros.map((j) => linhas[j].y2).reduce(math.max);
    final areaTxt = math.max(1, (bx2 - bx1) * (by2 - by1));
    if (reg.area.soma > math.max(40 * areaTxt, 0.3 * W * math.min(H, 1.5 * W))) continue;
    final rid = regioes.length;
    regioes.add(reg);
    for (final j in membros) {
      dono[j] = rid;
    }
  }
  final grupos = <Grupo>[];
  for (var rid = 0; rid < regioes.length; rid++) {
    final idx = [for (var j = 0; j < linhas.length; j++) if (dono[j] == rid) j];
    final membros = [for (final j in idx) linhas[j]];
    final cor = infos[idx.first].$2;
    final clusters = agruparProximas(membros, 1.6);
    if (clusters.length == 1) {
      grupos.add(Grupo(membros, 'balao', cor, regioes[rid]));
    } else {
      final subs = dividirRegiao(regioes[rid], clusters);
      for (var k = 0; k < clusters.length; k++) {
        grupos.add(Grupo(clusters[k], 'balao', cor, subs[k]));
      }
    }
  }
  final restantes = [for (var j = 0; j < linhas.length; j++) if (dono[j] < 0) j];
  final pos = {for (final j in restantes) identityHashCode(linhas[j]): j};
  for (final cl in agruparProximas([for (final j in restantes) linhas[j]])) {
    final idx = [for (final l in cl) pos[identityHashCode(l)]!];
    final lisos = [for (final j in idx) if (infos[j].$1) infos[j]];
    grupos.add(lisos.length >= idx.length / 2
        ? Grupo(cl, 'liso', lisos.first.$2)
        : Grupo(cl, 'arte', infos[idx.first].$2));
  }
  final juntos = juntarColunasAlinhadas(grupos);
  for (final g in juntos) {
    g.regiao ??= regiaoAberta(img, g);
    marcarTinta(img, g);
  }
  juntos.sort((a, b) => a.caixa.$2 != b.caixa.$2 ? a.caixa.$2.compareTo(b.caixa.$2) : a.caixa.$1.compareTo(b.caixa.$1));
  return juntos;
}

/// Cor predominante das letras originais (o que não é fundo).
List<int>? corDoTexto(Img img, int x0, int y0, int x1, int y1, Mascara sel, List<int> fundo) {
  final w = x1 - x0;
  final letras = <int>[];
  var total = 0;
  for (var y = y0; y < y1; y++) {
    var j = (y * img.w + x0) * 3;
    for (var x = 0; x < w; x++, j += 3) {
      if (sel.d[(y - y0) * w + x] == 0) continue;
      total++;
      final p = img.px;
      final d = math.max((p[j] - fundo[0]).abs(), math.max((p[j + 1] - fundo[1]).abs(), (p[j + 2] - fundo[2]).abs()));
      if (d > 90) letras.add(j);
    }
  }
  if (total < 10 || letras.length < math.max(8, 0.05 * total)) return null;
  final p = img.px;
  final coloridas = letras.where((j) {
    final mx = math.max(p[j], math.max(p[j + 1], p[j + 2])), mn = math.min(p[j], math.min(p[j + 1], p[j + 2]));
    return mx - mn > 60;
  }).toList();
  final usar = coloridas.length > 0.25 * letras.length ? coloridas : letras;
  final hist = List.generate(3, (_) => Int32List(256));
  for (final j in usar) {
    for (var c = 0; c < 3; c++) {
      hist[c][p[j + c]]++;
    }
  }
  return [for (final hc in hist) _medianaHist(hc, usar.length)];
}

/// Acha as letras originais inteiras e libera esse espaço para o texto novo.
void marcarTinta(Img img, Grupo g) {
  final r = g.regiao!;
  final ww = r.area.w, hh = r.area.h, x0 = r.x0, y0 = r.y0;
  final rect = mascaraRetangulos(g.linhas, x0, y0, x0 + ww, y0 + hh);
  g.corTexto = corDoTexto(img, x0, y0, x0 + ww, y0 + hh, rect, g.cor);
  if (g.tipo == 'arte') {
    g.tinta = tintaSobreArte(img, g, rect);
    return;
  }
  // Tudo abaixo só muda pixels perto do texto e da região: a conta é feita num
  // recorte (caixa da região e dos textos + folga) e volta no tamanho da
  // janela. Folga 2k+2 no balão fechado: o fechamento (dilatar k, dilatar k)
  // enxerga o mesmo que na janela inteira; fora do recorte tudo é zero.
  final k = math.max(3, (g.corpo * 0.5).toInt());
  var c0 = ww, d0 = hh, c1 = 0, d1 = 0;
  final ca = r.area.caixa();
  if (ca != null) {
    c0 = ca.$1;
    d0 = ca.$2;
    c1 = ca.$3;
    d1 = ca.$4;
  }
  for (final l in g.linhas) {
    final e = (l.altura * 0.45).toInt() + 3;
    c0 = math.min(c0, l.x1 - e - x0);
    d0 = math.min(d0, l.y1 - e - y0);
    c1 = math.max(c1, l.x2 + e - x0);
    d1 = math.max(d1, l.y2 + e - y0);
  }
  final folga = r.fechada ? 2 * k + 2 : 2;
  c0 = math.max(0, c0 - folga);
  d0 = math.max(0, d0 - folga);
  c1 = math.min(ww, c1 + folga);
  d1 = math.min(hh, d1 + folga);
  if (c0 >= c1 || d0 >= d1) (c0, d0, c1, d1) = (0, 0, ww, hh); // não deve acontecer: janela inteira
  final (tinta, area) = _tintaDoTexto(img, g, x0 + c0, y0 + d0, c1 - c0, d1 - d0, r.area.recorte(c0, d0, c1, d1), k);
  g.tinta = _colar(tinta, c0, d0, ww, hh);
  r.area = _colar(area, c0, d0, ww, hh);
}

Mascara _colar(Mascara m, int c0, int d0, int ww, int hh) {
  if (m.w == ww && m.h == hh) return m;
  final out = Mascara(ww, hh);
  for (var y = 0; y < m.h; y++) {
    out.d.setRange((d0 + y) * ww + c0, (d0 + y) * ww + c0 + m.w, m.d, y * m.w);
  }
  return out;
}

/// Letras do texto (manchas que encostam num retângulo do OCR, sem a borda
/// do balão) e a área livre, na janela (x0, y0, ww, hh) com a [area] dela.
(Mascara, Mascara) _tintaDoTexto(Img img, Grupo g, int x0, int y0, int ww, int hh, Mascara area, int k) {
  final rect = mascaraRetangulos(g.linhas, x0, y0, x0 + ww, y0 + hh);
  final limite = pertoDosTextos(g.linhas, x0, y0, x0 + ww, y0 + hh);
  final dist = distCor(img, x0, y0, x0 + ww, y0 + hh, g.cor);
  final tudo = limiar(dist, ww, hh, 48, acima: true);
  final estr = estrutura(tudo, retangulosPerto(g.linhas, x0, y0, x0 + ww, y0 + hh));
  // tinta_do_texto: manchas que encostam num retângulo do OCR
  final letras = tudo.e(limite).menos(estr);
  final sementes = letras.e(rect);
  final tinta0 = sementes.algum ? propagar(letras, sementes) : sementes;
  final tinta = dilatar(tinta0, 1).menos(estr);
  if (g.regiao!.fechada) {
    final fechado = dilatar(dilatar(area, k).nao(), k).nao();
    final mordida = fechado.menos(area).e(limite).e(tudo);
    if (mordida.algum) tinta.ouIgual(dilatar(mordida, 1).e(fechado));
  }
  final livre = rect.menos(estr);
  return (tinta, fecharFurinhos(area.ou(tinta).ou(livre)));
}

/// Só as letras (preenchimento + contorno) do texto sobre o desenho.
Mascara? tintaSobreArte(Img img, Grupo g, Mascara rect) {
  if (g.corTexto == null || !rect.algum) return null;
  final r = g.regiao!;
  final ww = r.area.w, hh = r.area.h;
  final k = math.max(2, (g.corpo * 0.25).toInt());
  final perto = dilatar(rect, k);
  final dist = distCor(img, r.x0, r.y0, r.x0 + ww, r.y0 + hh, g.corTexto!);
  var letra = limiar(dist, ww, hh, 69).e(perto);
  letra = propagar(letra, letra.e(rect));
  if (letra.soma < 0.05 * rect.soma) return null;
  final escuroClaro = Mascara(ww, hh);
  for (var y = 0; y < hh; y++) {
    var j = ((r.y0 + y) * img.w + r.x0) * 3;
    for (var x = 0; x < ww; x++, j += 3) {
      final l = 0.299 * img.px[j] + 0.587 * img.px[j + 1] + 0.114 * img.px[j + 2];
      if (l < 60 || l > 210) escuroClaro.d[y * ww + x] = 1;
    }
  }
  final borda = dilatar(letra, k).e(perto).e(escuroClaro);
  final tinta = dilatar(letra.ou(borda), 1).e(perto);
  if (tinta.soma > 0.9 * perto.soma) return null;
  return tinta;
}

/// Texto fora de balão: área em volta do texto original.
Regiao regiaoAberta(Img img, Grupo g) {
  final (x1, y1, x2, y2) = g.caixa;
  final w = x2 - x1, h = y2 - y1;
  final a = g.alturaLetra;
  double mx, my;
  if (g.vertical) {
    mx = math.max((math.max(2.2 * w, 0.8 * h) - w) / 2, a.toDouble());
    my = 0.1 * h;
  } else {
    mx = 0.12 * w + 0.6 * a;
    my = 0.25 * h + 0.4 * a;
  }
  final (x0, y0, xa, ya) = janela((x1, y1, x2, y2), mx, my, img.w, img.h);
  var area = Mascara(xa - x0, ya - y0)..d.fillRange(0, (xa - x0) * (ya - y0), 1);
  Mascara? fundo;
  if (g.tipo == 'liso') {
    final f = inundar(img, x0, y0, xa, ya, [for (final l in g.linhas) l.centro], g.cor, g.linhas);
    if (f is Mascara) {
      fundo = f;
      area = f.ou(mascaraRetangulos(g.linhas, x0, y0, xa, ya));
    }
  }
  return Regiao(x0, y0, area, fundo, false);
}

// ---------------------------------------------------------------- limpeza

/// Inpaint sem OpenCV (testes/desktop): puxa as cores das bordas, difundindo.
void inpaintSimples(Img jan, Mascara m) {
  final w = jan.w, h = jan.h;
  final conhecido = m.nao().d;
  final p = jan.px;
  for (var volta = 0; volta < 200; volta++) {
    var faltam = 0;
    final novo = Uint8List.fromList(conhecido);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (conhecido[i] != 0) continue;
        var s0 = 0, s1 = 0, s2 = 0, n = 0;
        for (final (dx, dy) in const [(-1, 0), (1, 0), (0, -1), (0, 1)]) {
          final xx = x + dx, yy = y + dy;
          if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
          final j = yy * w + xx;
          if (conhecido[j] == 0) continue;
          s0 += p[j * 3];
          s1 += p[j * 3 + 1];
          s2 += p[j * 3 + 2];
          n++;
        }
        if (n == 0) {
          faltam++;
          continue;
        }
        p[i * 3] = s0 ~/ n;
        p[i * 3 + 1] = s1 ~/ n;
        p[i * 3 + 2] = s2 ~/ n;
        novo[i] = 1;
      }
    }
    conhecido.setAll(0, novo);
    if (faltam == 0) break;
  }
}

/// Período de uma textura repetitiva (retícula) e quão forte ele é.
(int, double) periodo(Img faixa, int eixo, int maximo) {
  final w = faixa.w, h = faixa.h;
  final perfil = Float64List(w * h);
  for (var i = 0; i < w * h; i++) {
    perfil[i] = (faixa.px[i * 3] + faixa.px[i * 3 + 1] + faixa.px[i * 3 + 2]) / 3;
  }
  // tira a tendência suave (média 9x9 com borda repetida)
  const k = 9, r = k ~/ 2;
  final media = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var s = 0.0;
      for (var dy = -r; dy <= r; dy++) {
        final yy = (y + dy).clamp(0, h - 1);
        for (var dx = -r; dx <= r; dx++) {
          s += perfil[yy * w + (x + dx).clamp(0, w - 1)];
        }
      }
      media[y * w + x] = s / (k * k);
    }
  }
  var soma = 0.0;
  for (var i = 0; i < w * h; i++) {
    perfil[i] -= media[i];
    soma += perfil[i];
  }
  final m = soma / (w * h);
  var q = 0.0;
  for (var i = 0; i < w * h; i++) {
    perfil[i] -= m;
    q += perfil[i] * perfil[i];
  }
  final std = math.sqrt(q / (w * h));
  if (std < 5) return (0, 0.0);
  final base = q / (w * h) + 1e-6;
  final n = eixo == 0 ? h : w;
  var melhor = 0;
  var forca = 0.0;
  for (var p = 2; p < math.min(maximo, n ~/ 2); p++) {
    var s = 0.0;
    var cont = 0;
    if (eixo == 0) {
      for (var y = 0; y < h - p; y++) {
        for (var x = 0; x < w; x++) {
          s += perfil[y * w + x] * perfil[(y + p) * w + x];
        }
      }
      cont = (h - p) * w;
    } else {
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w - p; x++) {
          s += perfil[y * w + x] * perfil[y * w + x + p];
        }
      }
      cont = h * (w - p);
    }
    final c = s / (cont * base);
    if (c > forca) {
      melhor = p;
      forca = c;
    }
  }
  return (melhor, forca);
}

double _desvio(Img f) {
  var s = 0.0, q = 0.0;
  final n = f.px.length;
  for (var i = 0; i < n; i++) {
    s += f.px[i];
    q += f.px[i] * f.px[i];
  }
  final m = s / n;
  return math.sqrt(math.max(0, q / n - m * m));
}

/// Fundo de retícula: descobre o período numa faixa vizinha e ladrilha o buraco.
bool copiarTextura(Img img, int x0, int y0, Mascara mascara) {
  final cx = mascara.caixa();
  if (cx == null) return true;
  final by1 = y0 + cx.$2, by2 = y0 + cx.$4, bx1 = x0 + cx.$1, bx2 = x0 + cx.$3;
  final faixas = <(int, int, int, int)>[];
  for (final d in const [4, 10]) {
    faixas.addAll([
      (by1 - d - 28, by1 - d, bx1, bx2),
      (by2 + d, by2 + d + 28, bx1, bx2),
      (by1, by2, bx1 - d - 28, bx1 - d),
      (by1, by2, bx2 + d, bx2 + d + 28),
    ]);
  }
  for (var (fy1, fy2, fx1, fx2) in faixas) {
    fy1 = math.max(0, fy1);
    fy2 = math.min(img.h, fy2);
    fx1 = math.max(0, fx1);
    fx2 = math.min(img.w, fx2);
    if (fy2 - fy1 < 12 || fx2 - fx1 < 12) continue;
    final faixa = img.recorte(fx1, fy1, fx2, fy2);
    if (_desvio(faixa) < 6) continue;
    final (py, fy) = periodo(faixa, 0, (fy2 - fy1) ~/ 2);
    final (pxp, fx) = periodo(faixa, 1, math.min(40, (fx2 - fx1) ~/ 2));
    if (py < 2 || pxp < 2 || math.min(fy, fx) < 0.45) continue;
    // confere: ladrilhar a própria faixa reproduz ela?
    var erro = 0.0;
    for (var y = 0; y < faixa.h; y++) {
      for (var x = 0; x < faixa.w; x++) {
        final a = (y * faixa.w + x) * 3, b = ((y % py) * faixa.w + x % pxp) * 3;
        for (var c = 0; c < 3; c++) {
          erro += (faixa.px[a + c] - faixa.px[b + c]).abs();
        }
      }
    }
    if (erro / faixa.px.length > 22) continue;
    for (var y = by1; y < by2; y++) {
      final gy = fy1 + (y - fy1) % py;
      for (var x = bx1; x < bx2; x++) {
        if (!mascara.at(x - x0, y - y0)) continue;
        final gx = fx1 + (x - fx1) % pxp;
        final dst = (y * img.w + x) * 3, src = (gy * img.w + gx) * 3;
        img.px[dst] = img.px[src];
        img.px[dst + 1] = img.px[src + 1];
        img.px[dst + 2] = img.px[src + 2];
      }
    }
    return true;
  }
  return false;
}

/// Buraco maior que isto (px) vai direto para o inpaint (tempo no celular).
const maxPatchMatch = 120000;

/// Refaz o fundo sob o texto apagado, pelo tipo de fundo em volta:
/// retícula → ladrilha; borda suave (degradê, céu) → [difundir];
/// desenho/textura → [patchMatch]; sem retalhos/enorme → inpaint (TELEA).
void reconstruir(Img img, int x0, int y0, Mascara mascara, [FuncInpaint? inpaint]) {
  final cx = mascara.caixa();
  if (cx == null) return;
  if (copiarTextura(img, x0, y0, mascara)) return;
  final n = mascara.soma;
  if (n <= maxPatchMatch) {
    final bw = cx.$3 - cx.$1, bh = cx.$4 - cx.$2;
    final mg = math.min(160, math.max(24, math.max(bw, bh) ~/ 2 + 16));
    final a0 = math.max(0, x0 + cx.$1 - mg), b0 = math.max(0, y0 + cx.$2 - mg);
    final a1 = math.min(img.w, x0 + cx.$3 + mg), b1 = math.min(img.h, y0 + cx.$4 + mg);
    final rec = img.recorte(a0, b0, a1, b1);
    final m = Mascara(a1 - a0, b1 - b0);
    for (var y = cx.$2; y < cx.$4; y++) {
      for (var x = cx.$1; x < cx.$3; x++) {
        if (mascara.d[y * mascara.w + x] != 0) m.d[(y0 + y - b0) * m.w + x0 + x - a0] = 1;
      }
    }
    var ok = true;
    if (variacaoDaBorda(rec, m) < limiarBordaSuave) {
      difundir(rec, m);
    } else {
      ok = patchMatch(rec, m);
    }
    if (ok) {
      img.colar(rec, a0, b0);
      return;
    }
  }
  const mg = 12;
  final a0 = math.max(0, cx.$1 - mg), b0 = math.max(0, cx.$2 - mg);
  final a1 = math.min(mascara.w, cx.$3 + mg), b1 = math.min(mascara.h, cx.$4 + mg);
  final rec = img.recorte(x0 + a0, y0 + b0, x0 + a1, y0 + b1);
  (inpaint ?? inpaintPadrao)(rec, mascara.recorte(a0, b0, a1, b1));
  img.colar(rec, x0 + a0, y0 + b0);
}

/// Quanto a cor do fundo muda de um lado para outro (grade 4x4 de medianas).
double variacaoSuave(Img img, int x0, int y0, Mascara sel) {
  final w = sel.w, h = sel.h;
  final medias = <List<int>>[];
  for (var i = 0; i < 4; i++) {
    for (var j = 0; j < 4; j++) {
      final ya = i * h ~/ 4, yb = (i + 1) * h ~/ 4, xa = j * w ~/ 4, xb = (j + 1) * w ~/ 4;
      final sub = sel.recorte(xa, ya, xb, yb);
      if (sub.soma >= 20) medias.add(medianaCor(img, x0 + xa, y0 + ya, x0 + xb, y0 + yb, sub).$1);
    }
  }
  if (medias.length < 2) return 0;
  var mx = 0;
  for (var c = 0; c < 3; c++) {
    final v = medias.map((m) => m[c]);
    mx = math.max(mx, v.reduce(math.max) - v.reduce(math.min));
  }
  return mx.toDouble();
}

void limparGrupo(Img img, Grupo g, [FuncInpaint? inpaint]) {
  final m = math.max(2, g.corpo.toInt() ~/ 6);
  final r = g.regiao!;
  final ww = r.area.w, hh = r.area.h, x0 = r.x0, y0 = r.y0, x1 = x0 + ww, y1 = y0 + hh;
  if (g.tipo == 'arte') {
    final mask = (g.tinta != null && g.tinta!.w == ww && g.tinta!.h == hh)
        ? g.tinta!
        : mascaraRetangulos(g.linhas, x0, y0, x1, y1, 2);
    reconstruir(img, x0, y0, mask, inpaint);
    return;
  }
  // A limpeza só mexe perto da região e do texto: conta num recorte (caixa da
  // área, do fundo, da tinta e dos textos com a maior margem usada + 2 da
  // dilatação + 13 do inpaint de reserva) e a área volta no tamanho da janela.
  final tinta = g.tinta != null && g.tinta!.w == ww && g.tinta!.h == hh ? g.tinta : null;
  final mg = math.max(m, (g.corpo * 0.8).toInt() + 4) + 2 + 13;
  var c0 = ww, d0 = hh, c1 = 0, d1 = 0;
  void junta((int, int, int, int)? c) {
    if (c == null) return;
    c0 = math.min(c0, c.$1);
    d0 = math.min(d0, c.$2);
    c1 = math.max(c1, c.$3);
    d1 = math.max(d1, c.$4);
  }

  junta(r.area.caixa());
  junta(r.fundo?.caixa());
  junta(tinta?.caixa());
  for (final l in g.linhas) {
    junta((l.x1 - x0 - mg, l.y1 - y0 - mg, l.x2 - x0 + mg, l.y2 - y0 + mg));
  }
  c0 = math.max(0, c0 - 13);
  d0 = math.max(0, d0 - 13);
  c1 = math.min(ww, c1 + 13);
  d1 = math.min(hh, d1 + 13);
  if (c0 >= c1 || d0 >= d1 || (c0 == 0 && d0 == 0 && c1 == ww && d1 == hh)) {
    _limpar(img, g, r, tinta, m, inpaint);
    return;
  }
  final sub = Regiao(x0 + c0, y0 + d0, r.area.recorte(c0, d0, c1, d1), r.fundo?.recorte(c0, d0, c1, d1), r.fechada);
  _limpar(img, g, sub, tinta?.recorte(c0, d0, c1, d1), m, inpaint);
  r.area = _colar(sub.area, c0, d0, ww, hh);
}

void _limpar(Img img, Grupo g, Regiao r, Mascara? tinta, int m, FuncInpaint? inpaint) {
  final ww = r.area.w, hh = r.area.h, x0 = r.x0, y0 = r.y0, x1 = x0 + ww, y1 = y0 + hh;
  final apagar = tinta?.copia() ?? mascaraRetangulos(g.linhas, x0, y0, x1, y1, m);
  if (r.fechada && r.fundo != null) {
    final buracos = r.area.menos(r.fundo!).menos(apagar);
    final areaTxt = math.max(1, mascaraRetangulos(g.linhas, x0, y0, x1, y1).soma);
    final longe = buracos.menos(mascaraRetangulos(g.linhas, x0, y0, x1, y1, (g.corpo * 2.5).toInt()));
    if (buracos.soma <= 2.5 * areaTxt && longe.soma <= 0.05 * areaTxt) {
      apagar.ouIgual(dilatar(buracos, 2).e(r.area));
    } else {
      apagar.ouIgual(buracos.e(mascaraRetangulos(g.linhas, x0, y0, x1, y1, (g.corpo * 0.7).toInt())));
    }
  }
  var liso = true;
  if (r.fundo != null && r.fundo!.algum) {
    final sel = r.fundo!.menos(apagar);
    final (med, n) = medianaCor(img, x0, y0, x1, y1, sel);
    if (n > 30) {
      final dist = distCor(img, x0, y0, x1, y1, med);
      final hist = Int32List(256);
      for (var i = 0; i < dist.length; i++) {
        if (sel.d[i] != 0) hist[dist[i]]++;
      }
      var acc = 0, p90 = 255;
      for (var v = 0; v < 256; v++) {
        acc += hist[v];
        if (acc >= 0.9 * n) {
          p90 = v;
          break;
        }
      }
      liso = p90 < 8 || (p90 < 30 && variacaoSuave(img, x0, y0, sel) < 7);
      if (liso && !r.fechada) {
        // retícula clara passa no p90: mede numa faixa em volta do texto
        final faixa = mascaraRetangulos(g.linhas, x0, y0, x1, y1, (g.corpo * 0.8).toInt() + 4).menos(dilatar(apagar, 2));
        final dv = distCor(img, x0, y0, x1, y1, g.cor);
        var tot = 0, fora = 0;
        for (var i = 0; i < dv.length; i++) {
          if (faixa.d[i] == 0) continue;
          tot++;
          if (dv[i] > 35) fora++;
        }
        if (tot > 50 && fora / tot > 0.015) liso = false;
      }
    }
  }
  if (liso) {
    final zona = mascaraRetangulos(g.linhas, x0, y0, x1, y1, (g.corpo * 0.4).toInt() + 3);
    if (r.fechada) {
      apagar.ouIgual(zona.e(r.area));
    } else if (r.fundo != null) {
      apagar.ouIgual(zona.e(r.fundo!));
    }
    for (var y = 0; y < hh; y++) {
      for (var x = 0; x < ww; x++) {
        if (apagar.d[y * ww + x] == 0) continue;
        final j = ((y0 + y) * img.w + x0 + x) * 3;
        img.px[j] = g.cor[0];
        img.px[j + 1] = g.cor[1];
        img.px[j + 2] = g.cor[2];
      }
    }
  } else {
    reconstruir(img, x0, y0, apagar, inpaint);
  }
  if (r.fundo != null) {
    final sobrou = r.area.menos(r.fundo!).menos(apagar);
    final livre = fecharFurinhos(r.area.e(r.fundo!.ou(apagar)));
    r.area = sobrou.algum ? livre.menos(dilatar(sobrou, 4)) : livre;
  }
  final rect = mascaraRetangulos(g.linhas, x0, y0, x1, y1);
  if (r.area.e(rect).soma < 0.8 * rect.soma) r.area = r.area.ou(rect);
}

/// Onomatopeia do dicionário fora de balão em fundo quase liso vira texto
/// sobre a arte (apaga só as letras e reconstrói o fundo).
void virarArte(Img img, Grupo g) {
  g.tipo = 'arte';
  g.regiao = regiaoAberta(img, g);
  marcarTinta(img, g);
}
