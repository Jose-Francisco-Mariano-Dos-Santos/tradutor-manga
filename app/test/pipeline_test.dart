import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/nucleo/fonte.dart';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';

Img lerPpm(String caminho) {
  final b = gzip.decode(File(caminho).readAsBytesSync());
  // cabeçalho: P6\nW H\n255\n
  var pos = 0, campos = <String>[];
  while (campos.length < 4) {
    final ini = pos;
    while (b[pos] != 0x0a && b[pos] != 0x20) {
      pos++;
    }
    campos.add(String.fromCharCodes(b.sublist(ini, pos)));
    pos++;
  }
  final w = int.parse(campos[1]), h = int.parse(campos[2]);
  return Img(w, h, Uint8List.fromList(b.sublist(pos, pos + w * h * 3)));
}

void main() {
  final medidor = Medidor.deTtf(File('assets/fontes/ComicNeue-Bold.ttf').readAsBytesSync());
  final linhas = [
    for (final l in jsonDecode(File('test/fixtures/linhas.json').readAsStringSync()) as List)
      Linha(l[0], l[1], l[2], l[3], l[4], (l[5] as num).toDouble())
  ];
  const trads = {
    '안녕하세요 반가워요 친구': 'Olá, prazer em te conhecer, meu amigo querido!',
    '그날 이후로 모든 것이 변했다': 'Depois daquele dia, tudo mudou para sempre.',
  };

  test('fonte lida do .ttf', () {
    expect(medidor.tem('ã'.runes.first), isTrue);
    expect(medidor.largura(20, 'MMMM'), greaterThan(medidor.largura(20, 'iiii')));
    expect(medidor.capRatio, inInclusiveRange(0.5, 0.9));
  });

  test('página sintética 800x3000: mesmos grupos do Python e retícula intacta', () {
    final img = lerPpm('test/fixtures/pagina.ppm.gz');
    final orig = Uint8List.fromList(img.px);
    final sw = Stopwatch()..start();
    final a = analisar(img, linhas, const Config());
    final tAnalise = sw.elapsedMilliseconds;
    final tiposAntes = [for (final g in a.grupos) g.tipo]..sort();
    final desenhos = finalizar(a, trads, medidor);
    final tTotal = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print('analisar ${tAnalise}ms, total ${tTotal}ms, ${desenhos.length} desenhos, tipos $tiposAntes');
    // Python: 8 balões + 4 SFX (liso -> arte no analisar)
    expect(tiposAntes.where((t) => t == 'balao').length, 8);
    expect(a.prontas.length, 4); // 4x '쾅' -> BUM pelo dicionário
    expect(desenhos.length, 12);
    expect(desenhos.where((d) => d.linhas.join(' ') == 'BUM').length, 4);
    // retícula acima da onomatopeia do 1º quadro continua igual
    var dif = 0.0;
    for (var y = 390; y < 420; y++) {
      for (var x = 400; x < 700; x++) {
        for (var c = 0; c < 3; c++) {
          dif += (img.px[(y * img.w + x) * 3 + c] - orig[(y * img.w + x) * 3 + c]).abs();
        }
      }
    }
    expect(dif / (30 * 300 * 3), lessThan(6));
    // texto original do balão foi apagado (balão 1: letras pretas em ~ (170..368, 152..206))
    var pretos = 0;
    for (var y = 152; y < 206; y++) {
      for (var x = 170; x < 368; x++) {
        if (img.px[(y * img.w + x) * 3] < 60) pretos++;
      }
    }
    expect(pretos, lessThan(20));
    // nenhum desenho usa balão extra e os tamanhos são razoáveis
    for (final d in desenhos) {
      expect(d.elipse, isNull);
      expect(d.tam, inInclusiveRange(8, 90));
    }
  });

  test('REGRESSÃO: texto vertical fora do balão não vira um bloco gigante sobre o desenho', () {
    // página real (mangá colorido 1280 px): coluna "異界を滅ぼした後" de 31x196 px
    // sobre o desenho virava 5 linhas de ~230 px com letra de 32 px
    final r = math.Random(4);
    final img = Img.vazia(1280, 1800);
    for (var i = 0; i < img.px.length; i += 3) {
      final v = 90 + r.nextInt(120); // desenho com textura, sem fundo liso
      img.px[i] = v;
      img.px[i + 1] = (v * 0.8).toInt();
      img.px[i + 2] = 60;
    }
    for (var k = 0; k < 8; k++) {
      // 8 "ideogramas" pretos empilhados na coluna
      for (var y = 1184 + k * 24; y < 1184 + k * 24 + 20; y++) {
        for (var x = 406; x < 431; x++) {
          if ((x + y) % 5 != 0) img.px.fillRange((y * 1280 + x) * 3, (y * 1280 + x) * 3 + 3, 15);
        }
      }
    }
    final linha = Linha(403, 1182, 434, 1378, '異界を滅ぼした後', 0.6);
    const trad = 'Depois de destruir o outro mundo';
    final a = analisar(img, [linha], const Config(origem: 'ja', sfx: 'traduzir'));
    expect(a.grupos.single.tipo, isNot('balao'));
    final d = finalizar(a, {a.grupos.single.original: trad}, medidor).single;
    final larg = d.linhas.map((l) => medidor.largura(d.tam, l)).reduce(math.max);
    final area = larg * d.linhas.length * d.tam * 1.2;
    expect(area, lessThan(2.5 * 31 * 196), reason: 'tam ${d.tam}, ${d.linhas}');
    expect(d.tam, greaterThanOrEqualTo(12)); // ainda legível
  });

  test('REGRESSÃO: textos fora de balão vizinhos não se sobrepõem (página real, 21 linhas do OCR)', () {
    // Página 1 do "texto fora do balo 3": narrações verticais soltas. Cada
    // texto era encaixado sozinho: "俺たち勇者は…" e "異界を滅ぼすことが…"
    // ficavam um sobre o outro, o título (2 grupos) também, e o fundo em
    // degradê espremia um texto em 9 px dentro de um balão inventado.
    final linhas = [
      Linha(743, 361, 770, 559, '俺アレックスは', 0.68),
      Linha(456, 410, 485, 698, '俺たちが勇者に選ばれたのど、', 0.65),
      Linha(279, 642, 306, 867, '重なり合うように', 0.64),
      Linha(380, 411, 401, 573, 'ゲートが現れた。', 0.53),
      Linha(432, 410, 454, 585, 'ときを同じくして', 0.53),
      Linha(307, 642, 329, 879, '異界は我々の住む世界と', 0.51),
      Linha(404, 413, 429, 652, 'この世界と異界をつなぐ', 0.51),
      Linha(713, 362, 739, 685, 'その一つである剣に選れ。', 0.50),
      Linha(685, 361, 713, 649, '勇者の|人となっだ', 0.46),
      Linha(449, 926, 476, 1135, 'B美界の重男者と戦い', 0.43),
      Linha(505, 930, 530, 1071, '(俺たち勇者は欲', 0.41),
      Linha(376, 979, 400, 1177, '使命ど0れでる', 0.39),
      Linha(663, 27, 693, 243, '海造主である神が', 0.38),
      Linha(596, 29, 630, 197, 'Nの武器', 0.35),
      Linha(107, 1088, 132, 1339, '周辺での戦いにより', 0.34),
      Linha(56, 1071, 81, 1312, '戦況は優位に進んツる', 0.33),
      Linha(475, 926, 504, 1128, 'の向りう側の', 0.32),
      Linha(80, 1068, 108, 1425, '巽界の勇者の一人を打ち倒しなため', 0.28),
      Linha(399, 978, 424, 1180, '興界を域ぼすことが', 0.27),
      Linha(252, 644, 283, 885, 'いくつる存在もるつ', 0.25),
      Linha(696, 12, 727, 177, 'A0の世界の!', 0.21),
    ];
    // fundo como o da página: retícula no topo e embaixo, degradê no meio
    final r = math.Random(8);
    final img = Img.vazia(1280, 1808);
    for (var y = 0; y < 1808; y++) {
      for (var x = 0; x < 1280; x++) {
        final reticula = y < 300 || y > 900;
        final v = reticula ? ((x % 4 < 2 && y % 4 < 2) ? 90 : 230) : 235 - (y - 300) ~/ 12 + r.nextInt(3);
        img.px.fillRange((y * 1280 + x) * 3, (y * 1280 + x) * 3 + 3, v);
      }
    }
    for (final l in linhas) {
      for (var y = l.y1 + 2; y < l.y2 - 2; y++) {
        for (var x = l.x1 + 3; x < l.x2 - 3; x++) {
          if ((y ~/ 3 + x ~/ 4).isEven) img.px.fillRange((y * 1280 + x) * 3, (y * 1280 + x) * 3 + 3, 20);
        }
      }
    }
    final a = analisar(img, linhas, const Config(origem: 'ja', sfx: 'traduzir'));
    // traduções com o tamanho típico do português (≈ 2,3 letras por ideograma)
    const palavras = ['outro', 'mundo', 'herói', 'escolhido', 'portal', 'nosso', 'batalha', 'contra', 'que', 'de'];
    final trads = <String, String>{};
    for (final g in a.grupos) {
      final b = StringBuffer();
      var i = g.original.length;
      while (b.length < g.original.runes.length * 2.3) {
        if (b.isNotEmpty) b.write(' ');
        b.write(palavras[i++ % palavras.length]);
      }
      trads[g.original] = b.toString();
    }
    final ds = finalizar(a, trads, medidor);
    expect(ds.length, a.grupos.length);
    final cx = [for (final d in ds) caixaDoDesenho(d, medidor)];
    for (var i = 0; i < cx.length; i++) {
      for (var j = i + 1; j < cx.length; j++) {
        final p = cx[i], q = cx[j];
        final cruza = p[0] < q[2] && q[0] < p[2] && p[1] < q[3] && q[1] < p[3];
        expect(cruza, isFalse, reason: 'texto $i ${ds[i].linhas} x $j ${ds[j].linhas}');
      }
    }
    for (final d in ds) {
      expect(d.elipse, isNull, reason: 'balão inventado fora de balão: ${d.linhas}');
      expect(d.tam, greaterThanOrEqualTo(14), reason: '${d.linhas}');
    }
  });

  test('compor aplica alfa', () {
    final img = Img.vazia(4, 4);
    final rgba = Uint8List(4 * 4 * 4);
    for (var i = 0; i < 16; i++) {
      rgba[i * 4] = 255;
      rgba[i * 4 + 3] = i == 0 ? 255 : (i == 1 ? 128 : 0);
    }
    compor(img, [Camada(0, 0, 4, 4, rgba)]);
    expect(img.px[0], 255);
    expect(img.px[3], 128);
    expect(img.px[6], 0);
  });

  test('faixas p/ OCR pulam fundo liso', () {
    final img = Img.vazia(100, 3000);
    img.px.fillRange(0, img.px.length, 255);
    for (var y = 1000; y < 1100; y++) {
      for (var x = 10; x < 90; x += 3) {
        img.px[(y * 100 + x) * 3 + 1] = 0;
      }
    }
    final f = faixasDeConteudo(img, 2000);
    expect(f.length, 1);
    expect(f.first.$1, lessThanOrEqualTo(1000));
    expect(f.first.$2, greaterThanOrEqualTo(1100));
    expect(f.first.$2 - f.first.$1, lessThan(300));
  });
}
