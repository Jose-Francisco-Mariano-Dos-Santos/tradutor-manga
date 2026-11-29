// ignore_for_file: avoid_print
// Mostra como o motor agrupa as falas de uma página real (diagnóstico).
//   dart run tool/grupos.dart pagina.ppm.gz ocr.json [idioma]
import 'dart:convert';
import 'dart:io';

import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';

import 'bench.dart' show lerPpm;

void main(List<String> a) {
  final img = lerPpm(a[0]);
  final linhas = [for (final l in jsonDecode(File(a[1]).readAsStringSync()) as List) Linha.fromJson(l as Map)];
  final r = analisar(img, linhas, Config(origem: a.length > 2 ? a[2] : 'en'));
  for (final g in r.grupos) {
    final tag = r.falas.contains(g) ? 'FALA' : (r.frasesArte.contains(g) ? 'ARTE' : (r.prontas.containsKey(g) ? 'SFX ' : '----'));
    print('$tag ${g.tipo.padRight(5)} y=${g.caixa.$2.toString().padLeft(5)} n=${g.linhas.length} | ${g.original}');
  }
}
