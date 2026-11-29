// ignore_for_file: avoid_print
// Mostra como o motor agrupa as falas de uma página real (diagnóstico).
//   dart run tool/grupos.dart pagina.ppm.gz ocr.json [idioma] [--plano]
// --plano: encaixa traduções de tamanho típico (português ≈ 2,3 letras por
// ideograma) e lista onde cada texto ficou e quais se sobrepõem.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:tradutor_manga/nucleo/fonte.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';

import 'bench.dart' show lerPpm;

const _palavras = ['outro', 'mundo', 'herói', 'escolhido', 'portal', 'nosso', 'batalha', 'contra', 'que', 'de', 'o', 'a'];

/// Texto em português com o tamanho típico da tradução de [original].
String traducaoFalsa(String original) {
  final alvo = (original.runes.length * (original.runes.any((r) => r > 0x2E80) ? 2.3 : 1.1)).round();
  final b = StringBuffer();
  var i = original.length;
  while (b.length < alvo) {
    if (b.isNotEmpty) b.write(' ');
    b.write(_palavras[i++ % _palavras.length]);
  }
  return b.toString();
}

void main(List<String> a) {
  final args = a.where((x) => !x.startsWith('--')).toList();
  final img = lerPpm(args[0]);
  final linhas = [for (final l in jsonDecode(File(args[1]).readAsStringSync()) as List) Linha.fromJson(l as Map)];
  final r = analisar(img, linhas, Config(origem: args.length > 2 ? args[2] : 'en', sfx: 'traduzir'));
  for (final g in r.grupos) {
    final tag = r.falas.contains(g) ? 'FALA' : (r.frasesArte.contains(g) ? 'ARTE' : (r.prontas.containsKey(g) ? 'SFX ' : '----'));
    print('$tag ${g.tipo.padRight(5)} ${g.caixa} n=${g.linhas.length} | ${g.original}');
  }
  if (!a.contains('--plano')) return;
  final fonte = Medidor.deTtf(File('assets/fontes/ComicNeue-Bold.ttf').readAsBytesSync());
  final trads = {for (final g in r.grupos) g.original: traducaoFalsa(g.original)};
  final desenhos = finalizar(r, trads, fonte);
  print('\n${desenhos.length} textos desenhados');
  final caixas = [for (final d in desenhos) caixaDoDesenho(d, fonte)];
  for (var i = 0; i < desenhos.length; i++) {
    final d = desenhos[i], c = caixas[i];
    print('#$i tam ${d.tam} ${d.linhas.length} linhas, caixa ${c.map((v) => v.round()).toList()}'
        '${d.elipse != null ? ' +BALÃO EXTRA' : ''} | ${d.linhas.first}…');
  }
  var colisoes = 0;
  for (var i = 0; i < caixas.length; i++) {
    for (var j = i + 1; j < caixas.length; j++) {
      final a = caixas[i], b = caixas[j];
      final ix = math.min(a[2], b[2]) - math.max(a[0], b[0]), iy = math.min(a[3], b[3]) - math.max(a[1], b[1]);
      if (ix > 0 && iy > 0) {
        colisoes++;
        print('COLISÃO #$i x #$j: ${ix.round()}x${iy.round()} px');
      }
    }
  }
  print('$colisoes colisões');
}
