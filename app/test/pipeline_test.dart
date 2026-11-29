import 'dart:convert';
import 'dart:io';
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
