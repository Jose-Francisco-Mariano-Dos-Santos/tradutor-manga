// Diagramação: encaixa a tradução seguindo o contorno do balão.
// Porta do Diagramador do tradutor_manga.py v3.6 (com as otimizações:
// nº mínimo de linhas, saída antecipada e sem repetir a lista igual).
import 'dart:math' as math;
import 'dart:typed_data';

import 'fonte.dart';
import 'mascara.dart';
import 'modelos.dart';

const nbsp = ' ';
final _naoPalavra = RegExp(r'[^\p{L}\p{N}_]', unicode: true);
String _letras(String s) => s.replaceAll(_naoPalavra, '');

/// Palavras de 1–2 letras não ficam sozinhas no fim da linha.
List<String> colarCurtas(List<String> palavras) {
  final saida = <String>[];
  var i = 0;
  while (i < palavras.length) {
    var p = palavras[i];
    while (i + 1 < palavras.length) {
      final ult = _letras(p.split(nbsp).last);
      if (ult.isEmpty || ult.length > 2 || RegExp(r'[.!?,;:]$').hasMatch(p)) break;
      i++;
      p = '$p$nbsp${palavras[i]}';
    }
    saida.add(p);
    i++;
  }
  return saida;
}

double qualidade(List<String> linhas) {
  if (linhas.length <= 1) return 1.0;
  var nota = 1.0;
  for (var i = 0; i < linhas.length; i++) {
    final l = linhas[i];
    final letras = _letras(l);
    if (l.split(' ').length == 1 && letras.length <= 2) {
      nota *= 0.7;
    } else if (i == linhas.length - 1 && letras.length <= 3) {
      nota *= 0.85;
    }
  }
  return nota;
}

class Vaos {
  final Uint8List ok;
  final Int32List esq, dir;
  Vaos(this.ok, this.esq, this.dir);
}

typedef Larg = (double, double, double); // largura, x do centro, y do centro

class Diagramador {
  final Medidor fonte;
  Diagramador(this.fonte);

  double largura(int s, String t) => fonte.largura(s, t);

  /// Para cada linha de pixels: trecho livre que contém a coluna c.
  static Vaos vaos(Mascara area, num c0) {
    final w = area.w, h = area.h;
    final c = math.min(math.max(c0.toInt(), 0), w - 1);
    final ok = Uint8List(h), esq = Int32List(h), dir = Int32List(h);
    for (var y = 0; y < h; y++) {
      final b = y * w;
      ok[y] = area.d[b + c];
      var r = c;
      while (r < w && area.d[b + r] != 0) {
        r++;
      }
      dir[y] = r - 1;
      var l = c;
      while (l >= 0 && area.d[b + l] != 0) {
        l--;
      }
      esq[y] = l + 1;
    }
    return Vaos(ok, esq, dir);
  }

  static List<Larg>? larguras(Vaos v, double topo, int n, int lh, double padx, double pady) {
    final H = v.ok.length;
    final res = <Larg>[];
    for (var i = 0; i < n; i++) {
      final a = (topo + i * lh).round(), b = (topo + (i + 1) * lh).round();
      final a2 = (a - (i == 0 ? pady : 0)).round(), b2 = (b + (i == n - 1 ? pady : 0)).round();
      if (a2 < 0 || b2 > H || a >= b) return null;
      for (var y = a2; y < b2; y++) {
        if (v.ok[y] == 0) return null;
      }
      final borda = i == 0 || i == n - 1;
      final ya = borda ? a2 : a, yb = borda ? b2 : b;
      var L = -1 << 30, R = 1 << 30;
      for (var y = ya; y < yb; y++) {
        if (v.esq[y] > L) L = v.esq[y];
        if (v.dir[y] < R) R = v.dir[y];
      }
      final w = R - L + 1 - 2 * padx;
      if (w <= 4) return null;
      res.add((w, (L + R + 1) / 2, (a + b) / 2));
    }
    return res;
  }

  List<String>? quebrar(List<String> palavras, int s, List<double> ws, bool hifen) {
    final linhas = <String>[];
    var atual = '';
    var k = 0;
    final fila = palavras.reversed.toList();
    while (fila.isNotEmpty) {
      if (k >= ws.length) return null;
      final p = fila.last;
      final t = atual.isNotEmpty ? '$atual $p' : p;
      if (largura(s, t) <= ws[k]) {
        atual = t;
        fila.removeLast();
        continue;
      }
      if (atual.isNotEmpty) {
        linhas.add(atual);
        atual = '';
        k++;
        continue;
      }
      if (p.contains(nbsp)) {
        fila.removeLast();
        fila.addAll(p.split(nbsp).reversed);
        continue;
      }
      if (!hifen || p.length < 4) return null;
      var corte = 0;
      for (var j = p.length - 2; j > 1; j--) {
        if (largura(s, '${p.substring(0, j)}-') <= ws[k]) {
          corte = j;
          break;
        }
      }
      if (corte == 0) return null;
      linhas.add('${p.substring(0, corte)}-');
      fila[fila.length - 1] = p.substring(corte);
      k++;
    }
    if (atual.isNotEmpty) linhas.add(atual);
    return linhas;
  }

  (List<String>, List<Larg>)? tentar(List<String> palavras, int s, Vaos v, double cy, double padx, double pady, bool hifen) {
    final lh = fonte.alturaLinha(s);
    final H = v.ok.length;
    var nMin = 1;
    var wmax = 0.0;
    for (var y = 0; y < H; y++) {
      if (v.ok[y] != 0) wmax = math.max(wmax, (v.dir[y] - v.esq[y] + 1).toDouble());
    }
    wmax -= 2 * padx;
    if (wmax > 4) {
      final esp = largura(s, ' ');
      nMin = math.max(1, ((largura(s, palavras.join(' ')) + esp) / (wmax + esp)).floor());
    }
    for (var n = nMin; n <= math.max(1, H ~/ lh); n++) {
      final larg = larguras(v, cy - n * lh / 2, n, lh, padx, pady);
      if (larg == null) {
        if (n * lh > H) break;
        continue;
      }
      final linhas = quebrar(palavras, s, [for (final l in larg) l.$1], hifen);
      if (linhas == null) continue;
      if (linhas.length < n) {
        final n2 = linhas.length;
        final l2 = larguras(v, cy - n2 * lh / 2, n2, lh, padx, pady);
        if (l2 != null && List.generate(n2, (i) => largura(s, linhas[i]) <= l2[i].$1 + 0.5).every((x) => x)) {
          return (linhas, l2);
        }
        continue;
      }
      // equilibra: linhas de larguras parecidas
      var lo = 0.5, hi = 1.0;
      var melhor = linhas;
      for (var it = 0; it < 7; it++) {
        final f = (lo + hi) / 2;
        final t2 = quebrar(palavras, s, [for (final l in larg) l.$1 * f], hifen);
        if (t2 != null && t2.length <= n) {
          hi = f;
          melhor = t2;
        } else {
          lo = f;
        }
      }
      if (melhor.length == n) {
        if (n >= 2 && melhor.last.split(' ').length == 1 && _letras(melhor.last).length <= 5) {
          var f = hi;
          while (f > 0.45) {
            f -= 0.03;
            final t3 = quebrar(palavras, s, [for (final l in larg) l.$1 * f], hifen);
            if (t3 == null || t3.length > n) break;
            if (t3.length == n && t3.last.split(' ').length >= 2) {
              melhor = t3;
              break;
            }
          }
        }
        return (melhor, larg);
      }
      return (linhas, larg);
    }
    return null;
  }

  (int, (List<String>, List<Larg>))? _melhorTamanho(
      List<String> palavras, Vaos v, double cy, int smin, int smax, double padx, bool hifen) {
    (List<String>, List<Larg>)? ok(int s) => tentar(palavras, s, v, cy, padx, padx * 0.8, hifen);
    if (ok(smin) == null) return null;
    var lo = smin, hi = math.max(smin, smax);
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (ok(mid) != null) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return (lo, ok(lo)!);
  }

  Plano encaixar(String texto, Regiao reg, List<(double, double)> centros, int smin, int smax, double pad) {
    final soltas = texto.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (soltas.isEmpty) return Plano(smin, [], []);
    final coladas = colarCurtas(soltas);
    final iguais = coladas.length == soltas.length;
    final variantes = iguais ? [(coladas, 1.0)] : [(coladas, 1.0), (soltas, 0.9)];
    Plano? melhor;
    var melhorNota = -1.0;
    for (final (cx, cy) in centros) {
      final v = vaos(reg.area, cx - reg.x0);
      for (final (padx, hifen) in [(pad, false), (pad, true), (pad * 0.3, true)]) {
        var achou = false;
        for (final (palavras, bonus) in variantes) {
          final r = _melhorTamanho(palavras, v, cy - reg.y0, smin, smax, padx, hifen);
          if (r == null) continue;
          achou = true;
          final (tam, (linhas, larg)) = r;
          final nota = tam * bonus * (padx == pad ? 1.0 : 0.85) * qualidade(linhas);
          if (nota > melhorNota) {
            melhorNota = nota;
            melhor = Plano(tam, [for (final l in linhas) l.replaceAll(nbsp, ' ')],
                [for (final l in larg) (reg.x0 + l.$2, reg.y0 + l.$3)]);
          }
        }
        if (achou) break;
      }
      if (melhorNota >= smax) break;
    }
    if (melhor != null) return melhor;
    // nada coube: bloco ~1.6:1 no tamanho mínimo e um balão maior por cima
    final (cx, cy) = centros.first;
    final lh = fonte.alturaLinha(smin);
    var colunas = 0;
    for (var x = 0; x < reg.area.w; x++) {
      for (var y = 0; y < reg.area.h; y++) {
        if (reg.area.d[y * reg.area.w + x] != 0) {
          colunas++;
          break;
        }
      }
    }
    final largArea = math.max(40, (colunas * 0.8).toInt());
    (double, List<String>, double, double)? escolha;
    for (var larg = largArea; larg < largArea * 4; larg += math.max(8, largArea ~/ 8)) {
      final linhas = quebrar(colarCurtas(soltas), smin, List.filled(60, larg.toDouble()), true);
      if (linhas == null || linhas.isEmpty) continue;
      final w = linhas.map((l) => largura(smin, l)).reduce(math.max);
      final h = (linhas.length * lh).toDouble();
      final nota = (math.log((w / math.max(h, 1)) / 1.6)).abs();
      if (escolha == null || nota < escolha.$1) escolha = (nota, linhas, w, h);
    }
    escolha ??= (0, [texto], largura(smin, texto), lh.toDouble());
    final (_, linhas, w, h) = escolha;
    final topo = cy - h / 2;
    return Plano(
        smin,
        [for (final l in linhas) l.replaceAll(nbsp, ' ')],
        [for (var i = 0; i < linhas.length; i++) (cx, topo + (i + 0.5) * lh)],
        true,
        [cx - w / 2 / 0.78, cy - h / 2 / 0.74, cx + w / 2 / 0.78, cy + h / 2 / 0.74]);
  }
}

List<(double, double)> centrosCandidatos(Grupo g) {
  final (x1, y1, x2, y2) = g.caixa;
  final tx = (x1 + x2) / 2, ty = (y1 + y2) / 2;
  final r = g.regiao!;
  var n = 0;
  var sx = 0.0, sy = 0.0;
  var ymin = 1 << 30, ymax = -1;
  for (var y = 0; y < r.area.h; y++) {
    for (var x = 0; x < r.area.w; x++) {
      if (r.area.d[y * r.area.w + x] != 0) {
        n++;
        sx += x;
        sy += y;
        if (y < ymin) ymin = y;
        if (y > ymax) ymax = y;
      }
    }
  }
  if (n == 0) return [(tx, ty)];
  final rx = r.x0 + sx / n, ry = r.y0 + sy / n;
  if (n > 12 * math.max(1, (x2 - x1) * (y2 - y1))) {
    return [(tx, ty), ((3 * tx + rx) / 4, (3 * ty + ry) / 4)];
  }
  final cands = [((tx + rx) / 2, (ty + ry) / 2), (tx, ty), (rx, ry)];
  if (g.tipo == 'balao') {
    final hb = ymax - ymin;
    cands.addAll([for (final d in const [-0.08, 0.08]) (cands[0].$1, cands[0].$2 + d * hb)]);
  }
  return cands;
}
