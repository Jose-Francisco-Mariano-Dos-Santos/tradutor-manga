// ignore_for_file: avoid_print
// Impressão digital do motor (regiões, desenho e imagem final) em 4 variações da página
// sintética + tempo. Otimização tem que manter as impressões iguais:
//   dart compile exe tool/digital.dart -o /tmp/d && /tmp/d   (antes e depois; compare as linhas)
import 'dart:convert';
import 'dart:io';

import 'package:tradutor_manga/nucleo/fonte.dart';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';

import 'bench.dart' show lerPpm;

int h32(Iterable<int> v, [int h = 0x811c9dc5]) {
  for (final x in v) {
    h = ((h ^ (x & 0xff)) * 0x01000193) & 0xffffffff;
  }
  return h;
}

void main() {
  final medidor = Medidor.deTtf(File('assets/fontes/ComicNeue-Bold.ttf').readAsBytesSync());
  final linhas = [
    for (final l in jsonDecode(File('test/fixtures/linhas.json').readAsStringSync()) as List)
      Linha(l[0], l[1], l[2], l[3], l[4], (l[5] as num).toDouble()),
  ];
  final base = lerPpm('test/fixtures/pagina.ppm.gz');
  Img espelho(Img a) {
    final r = Img.vazia(a.w, a.h);
    for (var y = 0; y < a.h; y++) {
      for (var x = 0; x < a.w; x++) {
        final s = (y * a.w + x) * 3, d = (y * a.w + a.w - 1 - x) * 3;
        r.px[d] = a.px[s];
        r.px[d + 1] = a.px[s + 1];
        r.px[d + 2] = a.px[s + 2];
      }
    }
    return r;
  }

  final variantes = <String, (Img, List<Linha>)>{
    'inteira': (base, linhas),
    'espelho': (
      espelho(base),
      [for (final l in linhas) Linha(base.w - l.x2, l.y1, base.w - l.x1, l.y2, l.texto, l.conf)],
    ),
    'ate1500': (base.recorte(0, 0, base.w, 1500), linhas.where((l) => l.y2 <= 1500).toList()),
    'de700': (
      base.recorte(0, 700, base.w, 2600),
      [
        for (final l in linhas)
          if (l.y1 >= 700 && l.y2 <= 2600) Linha(l.x1, l.y1 - 700, l.x2, l.y2 - 700, l.texto, l.conf),
      ],
    ),
  };
  var total = 0;
  for (final MapEntry(key: nome, value: (img0, ls)) in variantes.entries) {
    final img = img0.recorte(0, 0, img0.w, img0.h);
    final sw = Stopwatch()..start();
    final a = analisar(img, ls, const Config());
    final ta = sw.elapsedMilliseconds;
    final trads = {
      for (final t in [...a.textosFalas, ...a.textosArte])
        t: 'Tradução de teste número ${t.length} com várias palavras',
    };
    final ds = finalizar(a, trads, medidor);
    total += sw.elapsedMilliseconds;
    var h = 0x811c9dc5;
    for (final g in a.grupos) {
      final r = g.regiao;
      h = h32([g.tipo.length, ...utf8.encode(g.original)], h);
      if (r != null) {
        h = h32([r.x0, r.y0, r.area.w, r.area.h, r.fechada ? 1 : 0, ...r.area.d], h);
        if (r.fundo != null) h = h32(r.fundo!.d, h);
      }
    }
    final hd = h32(utf8.encode(ds.map((d) => '${d.tam}|${d.borda}|${d.linhas}|${d.centros}').join(';')));
    print(
      '$nome: grupos=${a.grupos.length} regioes=${h.toRadixString(16)} desenho=${hd.toRadixString(16)} imagem=${h32(img.px).toRadixString(16)} analisar=${ta}ms total=${sw.elapsedMilliseconds}ms',
    );
  }
  print('TOTAL ${total}ms');
}
