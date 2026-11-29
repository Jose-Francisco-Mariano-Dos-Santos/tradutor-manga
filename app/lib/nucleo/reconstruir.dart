// Reconstrução do fundo onde o texto foi apagado (Dart puro, roda no isolate):
//  - [difundir]: "borrão guiado" — preenche puxando as cores da borda para
//    dentro numa pirâmide (empurra-puxa) e alisa (membrana). Para degradê,
//    céu, fundo de cor suave: sem a mancha borrada do TELEA.
//  - [patchMatch]: copia retalhos parecidos da vizinhança (PatchMatch de
//    Barnes et al. + votação de Wexler), multiescala. Para desenho, traços e
//    texturas que não se repetem certinho.
import 'dart:math' as math;
import 'dart:typed_data';

import 'imagem.dart';
import 'mascara.dart';

/// Dilatação quadrada (Chebyshev) de raio [r]: separável, O(N).
Mascara dilatarQuadrado(Mascara m, int r) {
  final w = m.w, h = m.h;
  final tmp = Uint8List(w * h), out = Mascara(w, h);
  for (var y = 0; y < h; y++) {
    var ultimo = -1 << 30; // último x com 1
    for (var x = 0; x < w + r; x++) {
      if (x < w && m.d[y * w + x] != 0) ultimo = x;
      final alvo = x - r;
      if (alvo >= 0 && alvo < w && x - ultimo <= 2 * r) tmp[y * w + alvo] = 1;
    }
  }
  for (var x = 0; x < w; x++) {
    var ultimo = -1 << 30;
    for (var y = 0; y < h + r; y++) {
      if (y < h && tmp[y * w + x] != 0) ultimo = y;
      final alvo = y - r;
      if (alvo >= 0 && alvo < h && y - ultimo <= 2 * r) out.d[alvo * w + x] = 1;
    }
  }
  return out;
}

/// Metade do tamanho: média dos pixels conhecidos de cada bloco 2x2.
/// [buracoSeTodos]: o bloco só é buraco se os 4 forem (pirâmide da difusão);
/// senão basta 1 (PatchMatch: nada do texto vaza para as fontes).
(Img, Mascara) _reduzir(Img im, Mascara b, bool buracoSeTodos) {
  final w = (im.w + 1) ~/ 2, h = (im.h + 1) ~/ 2;
  final r = Img.vazia(w, h), m = Mascara(w, h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var s0 = 0, s1 = 0, s2 = 0, n = 0, buracos = 0, total = 0;
      for (var dy = 0; dy < 2; dy++) {
        final yy = 2 * y + dy;
        if (yy >= im.h) continue;
        for (var dx = 0; dx < 2; dx++) {
          final xx = 2 * x + dx;
          if (xx >= im.w) continue;
          total++;
          final i = yy * im.w + xx;
          if (b.d[i] != 0) {
            buracos++;
            continue;
          }
          s0 += im.px[i * 3];
          s1 += im.px[i * 3 + 1];
          s2 += im.px[i * 3 + 2];
          n++;
        }
      }
      final j = (y * w + x) * 3;
      if (n > 0) {
        r.px[j] = s0 ~/ n;
        r.px[j + 1] = s1 ~/ n;
        r.px[j + 2] = s2 ~/ n;
      }
      m.d[y * w + x] = (buracoSeTodos ? buracos == total : buracos > 0) ? 1 : 0;
    }
  }
  return (r, m);
}

/// Preenche o buraco com a continuação suave da borda (sem inventar arestas).
void difundir(Img im, Mascara buraco) {
  if (!buraco.algum) return;
  final w = im.w, h = im.h;
  if (w >= 4 && h >= 4 && buraco.d.contains(0)) {
    final (pq, bq) = _reduzir(im, buraco, true);
    difundir(pq, bq);
    // interpolação bilinear do nível de baixo nos pixels do buraco
    for (var y = 0; y < h; y++) {
      final fy = math.max(0.0, math.min(pq.h - 1.0, (y - 0.5) / 2));
      final ya = fy.floor(), yb = math.min(pq.h - 1, ya + 1);
      final ty = fy - ya;
      for (var x = 0; x < w; x++) {
        if (buraco.d[y * w + x] == 0) continue;
        final fx = math.max(0.0, math.min(pq.w - 1.0, (x - 0.5) / 2));
        final xa = fx.floor(), xb = math.min(pq.w - 1, xa + 1);
        final tx = fx - xa;
        for (var c = 0; c < 3; c++) {
          final v00 = pq.px[(ya * pq.w + xa) * 3 + c], v01 = pq.px[(ya * pq.w + xb) * 3 + c];
          final v10 = pq.px[(yb * pq.w + xa) * 3 + c], v11 = pq.px[(yb * pq.w + xb) * 3 + c];
          final v = (v00 * (1 - tx) + v01 * tx) * (1 - ty) + (v10 * (1 - tx) + v11 * tx) * ty;
          im.px[(y * w + x) * 3 + c] = v.round().clamp(0, 255);
        }
      }
    }
  } else {
    // nível mais baixo: média do que é conhecido (ou cinza se nada)
    final (cor, n) = medianaCor(im, 0, 0, w, h, buraco.nao());
    for (var i = 0; i < w * h; i++) {
      if (buraco.d[i] == 0) continue;
      for (var c = 0; c < 3; c++) {
        im.px[i * 3 + c] = n > 0 ? cor[c] : 128;
      }
    }
  }
  // alisa (membrana: cada pixel vira a média dos 4 vizinhos), só no buraco
  final idx = [for (var i = 0; i < w * h; i++) if (buraco.d[i] != 0) i];
  for (var volta = 0; volta < 12; volta++) {
    for (final i in idx) {
      final x = i % w, y = i ~/ w;
      for (var c = 0; c < 3; c++) {
        var s = 0, n = 0;
        if (x > 0) {
          s += im.px[(i - 1) * 3 + c];
          n++;
        }
        if (x < w - 1) {
          s += im.px[(i + 1) * 3 + c];
          n++;
        }
        if (y > 0) {
          s += im.px[(i - w) * 3 + c];
          n++;
        }
        if (y < h - 1) {
          s += im.px[(i + w) * 3 + c];
          n++;
        }
        im.px[i * 3 + c] = (s + n ~/ 2) ~/ n;
      }
    }
  }
}

/// Abaixo disto (variação média da borda) o fundo é suave: [difundir].
const limiarBordaSuave = 3.5;

/// Quanto a borda do buraco varia (média da maior diferença por canal entre
/// vizinhos conhecidos num anel de [largura] px). Baixo = fundo suave.
double variacaoDaBorda(Img im, Mascara buraco, [int largura = 4]) {
  final anel = dilatarQuadrado(buraco, largura).menos(buraco);
  final w = im.w, p = im.px;
  var soma = 0, n = 0;
  for (var i = 0; i < anel.d.length; i++) {
    if (anel.d[i] == 0) continue;
    final x = i % w;
    for (final j in [if (x < w - 1) i + 1, if (i + w < anel.d.length) i + w]) {
      if (anel.d[j] == 0) continue;
      var d = 0;
      for (var c = 0; c < 3; c++) {
        d = math.max(d, (p[i * 3 + c] - p[j * 3 + c]).abs());
      }
      soma += d;
      n++;
    }
  }
  return n == 0 ? 0 : soma / n;
}

/// Preenche o buraco copiando retalhos de [2*raio+1] px parecidos do resto
/// da imagem. false = não há retalhos inteiros fora do buraco (imagem
/// pequena demais): o chamador usa outro método.
bool patchMatch(Img im, Mascara buraco, {int raio = 3, int semente = 7}) {
  if (!buraco.algum) return true;
  final rnd = math.Random(semente);
  // pirâmide: reduz enquanto ainda cabem retalhos com folga
  final niveis = <(Img, Mascara)>[(im, buraco)];
  while (niveis.length < 6) {
    final (a, b) = niveis.last;
    if (math.min(a.w, a.h) < 8 * (2 * raio + 1) ~/ 2 || math.max(a.w, a.h) <= 48) break;
    final r = _reduzir(a, b, false);
    if (!r.$2.d.contains(0)) break;
    niveis.add(r);
  }
  Int32List? nnf;
  var anterior = -1;
  for (var k = niveis.length - 1; k >= 0; k--) {
    final (a, b) = niveis[k];
    if (k == niveis.length - 1) {
      difundir(a, b); // chute inicial suave no nível mais baixo
    } else {
      // começa do resultado do nível de baixo (vizinho mais próximo)
      final (pq, _) = niveis[k + 1];
      for (var i = 0; i < a.w * a.h; i++) {
        if (b.d[i] == 0) continue;
        final x = math.min(pq.w - 1, (i % a.w) ~/ 2), y = math.min(pq.h - 1, (i ~/ a.w) ~/ 2);
        for (var c = 0; c < 3; c++) {
          a.px[i * 3 + c] = pq.px[(y * pq.w + x) * 3 + c];
        }
      }
    }
    final r = _Nivel(a, b, raio, rnd);
    if (!r.temFontes) {
      if (k == 0) return false;
      nnf = null;
      anterior = -1;
      continue;
    }
    r.iniciar(nnf, anterior);
    // nível fino: as 2 últimas voltas copiam do melhor retalho (sem média),
    // senão a mistura de retalhos achata o grão da textura
    const voltas = 4;
    for (var v = 0; v < voltas; v++) {
      r.buscar(v);
      r.votar(final_: k == 0 && v >= voltas - 2);
    }
    nnf = r.nnf;
    anterior = a.w;
  }
  return true;
}

class _Nivel {
  final Img im;
  final Mascara buraco;
  final int raio;
  final math.Random rnd;
  final int w, h;
  late final Uint8List fonte; // 1 = centro de retalho todo conhecido
  late final List<int> fontes, alvos;
  late final Int32List nnf;
  late final Int32List custo;

  _Nivel(this.im, this.buraco, this.raio, this.rnd)
      : w = im.w,
        h = im.h {
    final perto = dilatarQuadrado(buraco, raio);
    fonte = Uint8List(w * h);
    final f = <int>[], a = <int>[];
    for (var y = raio; y < h - raio; y++) {
      for (var x = raio; x < w - raio; x++) {
        final i = y * w + x;
        if (perto.d[i] == 0) {
          fonte[i] = 1;
          f.add(i);
        } else {
          a.add(i);
        }
      }
    }
    fontes = f;
    alvos = a;
    nnf = Int32List(w * h)..fillRange(0, w * h, -1);
    custo = Int32List(w * h);
  }

  bool get temFontes => fontes.isNotEmpty;

  int _dist(int p, int q, int limite) {
    final px = im.px;
    var s = 0;
    for (var dy = -raio; dy <= raio; dy++) {
      var a = ((p ~/ w + dy) * w + p % w - raio) * 3, b = ((q ~/ w + dy) * w + q % w - raio) * 3;
      for (var k = 0; k < (2 * raio + 1) * 3; k++, a++, b++) {
        final d = px[a] - px[b];
        s += d * d;
      }
      if (s >= limite) return s;
    }
    return s;
  }

  /// [ant]: NNF do nível de baixo (largura [wAnt]), dobrado para este.
  void iniciar(Int32List? ant, int wAnt) {
    final hAnt = ant == null ? 0 : ant.length ~/ wAnt;
    for (final p in alvos) {
      var q = -1;
      if (ant != null) {
        final x = p % w, y = p ~/ w;
        final xa = math.min(wAnt - 1, x ~/ 2), ya = math.min(hAnt - 1, y ~/ 2);
        final qa = ant[ya * wAnt + xa];
        if (qa >= 0) {
          final qx = 2 * (qa % wAnt) + x % 2, qy = 2 * (qa ~/ wAnt) + y % 2;
          if (qx < w && qy < h && fonte[qy * w + qx] != 0) q = qy * w + qx;
        }
      }
      if (q < 0) q = fontes[rnd.nextInt(fontes.length)];
      nnf[p] = q;
      custo[p] = _dist(p, q, 1 << 62);
    }
  }

  void _tentar(int p, int qx, int qy) {
    if (qx < raio || qy < raio || qx >= w - raio || qy >= h - raio) return;
    final q = qy * w + qx;
    if (fonte[q] == 0 || q == nnf[p]) return;
    final d = _dist(p, q, custo[p]);
    if (d < custo[p]) {
      custo[p] = d;
      nnf[p] = q;
    }
  }

  /// Uma volta de propagação + busca aleatória (alterna o sentido).
  void buscar(int volta) {
    final ida = volta.isEven;
    final passo = ida ? -1 : 1;
    final n = alvos.length;
    // custos mudam porque os pixels do buraco mudaram na votação
    for (final p in alvos) {
      custo[p] = _dist(p, nnf[p], 1 << 62);
    }
    for (var t = 0; t < n; t++) {
      final p = alvos[ida ? t : n - 1 - t];
      final x = p % w, y = p ~/ w;
      // vizinho já visitado nesta volta: o retalho dele deslocado de 1
      for (final viz in [p + passo, p + passo * w]) {
        if (viz < 0 || viz >= w * h) continue;
        final qv = nnf[viz];
        if (qv < 0) continue;
        _tentar(p, qv % w - (viz % w - x), qv ~/ w - (viz ~/ w - y));
      }
      if (custo[p] == 0) continue;
      var rad = math.max(w, h);
      while (rad >= 1) {
        final q = nnf[p];
        _tentar(p, q % w + rnd.nextInt(2 * rad + 1) - rad, q ~/ w + rnd.nextInt(2 * rad + 1) - rad);
        rad ~/= 2;
      }
    }
  }

  /// Cada pixel do buraco vira a média (pesada pela semelhança) dos pixels
  /// que os retalhos que o cobrem trazem. [final_]: copia o do melhor
  /// retalho (nitidez, sem a média borrar).
  void votar({required bool final_}) {
    if (alvos.isEmpty) return;
    final soma = Float64List(w * h * 3), peso = Float64List(w * h);
    final melhor = Int32List(w * h)..fillRange(0, w * h, -1);
    final melhorCusto = Int32List(w * h)..fillRange(0, w * h, 0x7fffffff);
    final cs = [for (final p in alvos) custo[p]]..sort();
    final sigma2 = math.max(1.0, cs[(cs.length * 3) ~/ 4].toDouble());
    final px = im.px;
    for (final p in alvos) {
      final q = nnf[p];
      final pw = math.exp(-custo[p] / sigma2);
      final cp = custo[p];
      for (var dy = -raio; dy <= raio; dy++) {
        for (var dx = -raio; dx <= raio; dx++) {
          final i = p + dy * w + dx;
          if (buraco.d[i] == 0) continue;
          final j = q + dy * w + dx;
          soma[i * 3] += pw * px[j * 3];
          soma[i * 3 + 1] += pw * px[j * 3 + 1];
          soma[i * 3 + 2] += pw * px[j * 3 + 2];
          peso[i] += pw;
          if (cp < melhorCusto[i]) {
            melhorCusto[i] = cp;
            melhor[i] = j;
          }
        }
      }
    }
    for (var i = 0; i < w * h; i++) {
      if (buraco.d[i] == 0) continue;
      if (final_ && melhor[i] >= 0) {
        final j = melhor[i];
        px[i * 3] = px[j * 3];
        px[i * 3 + 1] = px[j * 3 + 1];
        px[i * 3 + 2] = px[j * 3 + 2];
      } else if (peso[i] > 0) {
        for (var c = 0; c < 3; c++) {
          px[i * 3 + c] = (soma[i * 3 + c] / peso[i]).round().clamp(0, 255);
        }
      }
    }
  }
}
