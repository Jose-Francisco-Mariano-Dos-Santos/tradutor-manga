// OCR no aparelho (ML Kit v2): sem internet, sem cota. Recebe as faixas já
// reduzidas em RGBA direto da memória (sem gravar arquivo temporário).
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../nucleo/modelos.dart';
import 'processador.dart' show Ocr;
import 'trabalhador.dart';

TextRecognitionScript scriptDo(String idioma) => switch (idioma) {
      'ko' => TextRecognitionScript.korean,
      'ja' => TextRecognitionScript.japanese,
      'zh' || 'zh-tw' => TextRecognitionScript.chinese,
      _ => TextRecognitionScript.latin,
    };

class LeitorOcr implements Ocr {
  final String idioma;
  final TextRecognizer _rec;
  LeitorOcr(this.idioma) : _rec = TextRecognizer(script: scriptDo(idioma));

  @override
  Future<List<Linha>> ler(Aberta pagina) async {
    final out = <Linha>[];
    for (final f in pagina.faixas) {
      final r = await _rec.processImage(InputImage.fromBitmap(bitmap: f.rgba, width: f.w, height: f.h));
      for (final b in r.blocks) {
        for (final l in b.lines) {
          final bb = l.boundingBox;
          out.add(Linha(bb.left / f.escala, f.y0 + bb.top / f.escala, bb.right / f.escala,
              f.y0 + bb.bottom / f.escala, l.text, l.confidence ?? 1.0));
        }
      }
    }
    return removerDuplicadas(out);
  }

  @override
  Future<void> fechar() => _rec.close();
}

/// Tira linhas lidas duas vezes na emenda entre faixas.
List<Linha> removerDuplicadas(List<Linha> linhas) {
  double area(Linha l) => (l.w * l.h).clamp(1, 1 << 40).toDouble();
  final ord = [...linhas]..sort((a, b) => a.conf != b.conf ? b.conf.compareTo(a.conf) : area(b).compareTo(area(a)));
  final res = <Linha>[];
  for (final l in ord) {
    final dup = res.any((r) {
      final ix = (l.x2 < r.x2 ? l.x2 : r.x2) - (l.x1 > r.x1 ? l.x1 : r.x1);
      final iy = (l.y2 < r.y2 ? l.y2 : r.y2) - (l.y1 > r.y1 ? l.y1 : r.y1);
      if (ix <= 0 || iy <= 0) return false;
      return ix * iy / (area(l) < area(r) ? area(l) : area(r)) >= 0.5;
    });
    if (!dup) res.add(l);
  }
  return res;
}
