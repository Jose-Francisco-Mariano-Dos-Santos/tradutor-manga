// ignore_for_file: avoid_print
// Tempo por etapa da análise (AOT).
import 'dart:io';
import 'dart:convert';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/texto.dart';
import 'bench.dart' show lerPpm;

void main() {
  final img = lerPpm('test/fixtures/pagina.ppm.gz');
  final linhas = filtrarRuido([
    for (final l in jsonDecode(File('test/fixtures/linhas.json').readAsStringSync()) as List)
      Linha(l[0], l[1], l[2], l[3], l[4], (l[5] as num).toDouble())
  ], 'ko', img.w, img.h);
  for (var rep = 0; rep < 3; rep++) {
    final sw = Stopwatch()..start();
    final infos = [for (final l in linhas) analisarFundo(img, l, linhas)];
    final t1 = sw.elapsedMicroseconds;
    var tb = 0;
    final regs = <Regiao?>[];
    for (var i = 0; i < linhas.length; i++) {
      final s2 = Stopwatch()..start();
      final pass = [for (var j = 0; j < linhas.length; j++) if (infos[j].$1 && corParecida(infos[j].$2, infos[i].$2)) linhas[j]];
      regs.add(detectarBalao(img, linhas[i], pass, infos[i].$2));
      tb += s2.elapsedMicroseconds;
    }
    final s3 = Stopwatch()..start();
    final gs = agrupar(img, linhas);
    final tg = s3.elapsedMicroseconds;
    print('fundo ${t1 ~/ 1000}ms | detectarBalao x${linhas.length} ${tb ~/ 1000}ms | agrupar inteiro ${tg ~/ 1000}ms (${gs.length} grupos)');
  }
}
