// ignore_for_file: avoid_print
// Benchmark AOT do motor (dart compile exe tool/bench.dart). Mesma página do teste.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tradutor_manga/nucleo/fonte.dart';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';

Img lerPpm(String caminho) {
  final b = gzip.decode(File(caminho).readAsBytesSync());
  var pos = 0;
  final campos = <String>[];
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

void main(List<String> args) {
  final medidor = Medidor.deTtf(File('assets/fontes/ComicNeue-Bold.ttf').readAsBytesSync());
  final linhas = [
    for (final l in jsonDecode(File('test/fixtures/linhas.json').readAsStringSync()) as List)
      Linha(l[0], l[1], l[2], l[3], l[4], (l[5] as num).toDouble())
  ];
  const trads = {
    '안녕하세요 반가워요 친구': 'Olá, prazer em te conhecer, meu amigo querido!',
    '그날 이후로 모든 것이 변했다': 'Depois daquele dia, tudo mudou para sempre.',
  };
  final base = lerPpm('test/fixtures/pagina.ppm.gz');
  final altura = args.isNotEmpty ? int.parse(args[0]) : base.h;
  final ls = linhas.where((l) => l.y2 <= altura).toList();
  var melhorA = 1 << 30, melhorT = 1 << 30;
  for (var i = 0; i < 6; i++) {
    final img = base.recorte(0, 0, base.w, altura);
    final sw = Stopwatch()..start();
    final a = analisar(img, ls, const Config());
    final ta = sw.elapsedMilliseconds;
    finalizar(a, trads, medidor);
    final tt = sw.elapsedMilliseconds;
    if (ta < melhorA) melhorA = ta;
    if (tt < melhorT) melhorT = tt;
  }
  print('800x$altura: analisar ${melhorA}ms, total ${melhorT}ms');
}
