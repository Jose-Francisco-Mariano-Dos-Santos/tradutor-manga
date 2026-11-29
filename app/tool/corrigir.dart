// ignore_for_file: avoid_print
// Mostra o que a correção do OCR mudaria em frases reais (diagnóstico).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tradutor_manga/nucleo/dicionario.dart';

void main(List<String> a) {
  final dic = Dicionario(Uint8List.fromList(gzip.decode(File('assets/dicionario/ingles.txt.gz').readAsBytesSync())));
  final frases = (jsonDecode(File(a[0]).readAsStringSync()) as List).cast<String>();
  var n = 0;
  for (final f in frases) {
    final c = corrigirOcrIngles(f, dic);
    if (c != f) {
      n++;
      print('$f  =>  $c');
    }
  }
  print('$n de ${frases.length} linhas mudaram');
}
