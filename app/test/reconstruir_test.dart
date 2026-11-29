// Reconstrução do fundo (fase 2): borrão guiado em degradê, PatchMatch em
// desenho/textura, escolha por região e queda para o inpaint.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/mascara.dart';
import 'package:tradutor_manga/nucleo/reconstruir.dart';

Img gerar(int w, int h, List<int> Function(int x, int y) cor) {
  final im = Img.vazia(w, h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final c = cor(x, y);
      for (var k = 0; k < 3; k++) {
        im.px[(y * w + x) * 3 + k] = c[k];
      }
    }
  }
  return im;
}

Mascara retangulo(int w, int h, int x0, int y0, int x1, int y1) {
  final m = Mascara(w, h);
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      m.d[y * w + x] = 1;
    }
  }
  return m;
}

/// Erro médio absoluto (por canal) só nos pixels do buraco.
double erro(Img a, Img b, Mascara m) {
  var s = 0, n = 0;
  for (var i = 0; i < m.d.length; i++) {
    if (m.d[i] == 0) continue;
    for (var c = 0; c < 3; c++) {
      s += (a.px[i * 3 + c] - b.px[i * 3 + c]).abs();
    }
    n += 3;
  }
  return s / n;
}

/// Desvio do brilho nos pixels da máscara (textura preservada x achatada).
double desvio(Img a, Mascara m) {
  final v = [
    for (var i = 0; i < m.d.length; i++)
      if (m.d[i] != 0) (a.px[i * 3] + a.px[i * 3 + 1] + a.px[i * 3 + 2]) / 3
  ];
  final med = v.reduce((x, y) => x + y) / v.length;
  return math.sqrt(v.map((x) => (x - med) * (x - med)).reduce((x, y) => x + y) / v.length);
}

Img copia(Img a) => Img(a.w, a.h, Uint8List.fromList(a.px));

void main() {
  test('dilatarQuadrado = dilatação de Chebyshev (força bruta)', () {
    final r = math.Random(3);
    final m = Mascara(23, 17);
    for (var i = 0; i < 12; i++) {
      m.d[r.nextInt(m.d.length)] = 1;
    }
    for (final raio in [1, 3]) {
      final d = dilatarQuadrado(m, raio);
      for (var y = 0; y < 17; y++) {
        for (var x = 0; x < 23; x++) {
          var esperado = false;
          for (var yy = math.max(0, y - raio); yy <= math.min(16, y + raio); yy++) {
            for (var xx = math.max(0, x - raio); xx <= math.min(22, x + raio); xx++) {
              if (m.at(xx, yy)) esperado = true;
            }
          }
          expect(d.at(x, y), esperado, reason: 'raio $raio em ($x,$y)');
        }
      }
    }
  });

  test('degradê: borrão guiado continua o degradê (sem mancha)', () {
    final orig = gerar(160, 100, (x, y) => [40 + x, 30 + 2 * y, 200 - x ~/ 2]);
    final m = retangulo(160, 100, 50, 35, 110, 65);
    expect(variacaoDaBorda(orig, m), lessThan(limiarBordaSuave));
    final im = copia(orig);
    difundir(im, m);
    expect(erro(im, orig, m), lessThan(2.5));
  });

  test('aresta diagonal: PatchMatch continua o traço nítido; o simples borra', () {
    // metade escura / metade clara separadas por uma diagonal, com ruído leve
    final r = math.Random(1);
    final orig = gerar(140, 140, (x, y) {
      final v = (y > x * 0.8 + 10 ? 40 : 220) + r.nextInt(7) - 3;
      return [v, v, v];
    });
    final m = retangulo(140, 140, 50, 50, 80, 80);
    final pm = copia(orig), simples = copia(orig);
    expect(patchMatch(pm, m), isTrue);
    inpaintSimples(simples, m);
    final ePm = erro(pm, orig, m), eSimples = erro(simples, orig, m);
    expect(ePm, lessThan(0.6 * eSimples), reason: 'PatchMatch $ePm x simples $eSimples');
  });

  test('textura irregular: PatchMatch mantém o "grão"; difusão achata', () {
    final r = math.Random(5);
    final orig = gerar(150, 120, (x, y) {
      final v = r.nextInt(4) == 0 ? 60 : 200; // pontos espalhados sem período
      return [v, v, v];
    });
    final m = retangulo(150, 120, 55, 40, 95, 80);
    final pm = copia(orig);
    expect(patchMatch(pm, m), isTrue);
    final ref = desvio(orig, m);
    expect(desvio(pm, m), greaterThan(0.7 * ref));
    final dif = copia(orig);
    difundir(dif, m);
    expect(desvio(dif, m), lessThan(0.3 * ref));
  });

  test('imagem pequena demais: PatchMatch recusa; reconstruir cai no inpaint', () {
    final im = gerar(6, 6, (x, y) => [x * 40, y * 40, 0]);
    final m = retangulo(6, 6, 2, 2, 4, 4);
    expect(patchMatch(copia(im), m), isFalse);
    var chamadas = 0;
    reconstruir(im, 0, 0, m, (rec, mk) => chamadas++);
    expect(chamadas, 1);
  });

  test('reconstruir na página: só mexe no buraco; desenho vai pelo PatchMatch', () {
    final r = math.Random(9);
    final pagina = gerar(300, 240, (x, y) {
      final v = (x ~/ 9 + y ~/ 13).isEven ? 70 + r.nextInt(30) : 190 + r.nextInt(30);
      return [v, v ~/ 2 + 60, 255 - v];
    });
    final orig = copia(pagina);
    // máscara numa janela (100,60)-(220,180) como as dos grupos
    final m = retangulo(120, 120, 30, 40, 80, 70);
    var inpaint = 0;
    reconstruir(pagina, 100, 60, m, (rec, mk) => inpaint++);
    expect(inpaint, 0);
    for (var y = 0; y < 240; y++) {
      for (var x = 0; x < 300; x++) {
        final dentro = x >= 130 && x < 180 && y >= 100 && y < 130;
        if (dentro) continue;
        final i = (y * 300 + x) * 3;
        expect(pagina.px.sublist(i, i + 3), orig.px.sublist(i, i + 3), reason: 'mudou fora: ($x,$y)');
      }
    }
  });
}
