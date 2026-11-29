// Texto desenhado na GPU (Impeller/Skia): cada balão vira uma camada pequena
// (PictureRecorder -> toImage), que volta em RGBA para o isolate compor.
// Camadas pequenas: nunca estoura o limite de textura, nem em webtoon gigante.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../nucleo/motor.dart';

const familiaFonte = 'ComicNeue';

Color _cor(List<int> c) => Color.fromARGB(255, c[0], c[1], c[2]);

TextPainter _pintor(String t, int tam, Paint p) => TextPainter(
      text: TextSpan(text: t, style: TextStyle(fontFamily: familiaFonte, fontSize: tam.toDouble(), foreground: p)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

Future<Camada?> desenharCamada(Desenho d) async {
  final preench = Paint()..color = _cor(d.corTexto);
  final contorno = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.0 * d.borda
    ..strokeJoin = StrokeJoin.round
    ..color = _cor(d.corBorda);
  final itens = <(TextPainter, TextPainter?, Offset)>[];
  var x0 = double.infinity, y0 = double.infinity, x1 = -double.infinity, y1 = -double.infinity;
  for (var i = 0; i < d.linhas.length; i++) {
    final f = _pintor(d.linhas[i], d.tam, preench);
    final s = d.borda > 0 ? _pintor(d.linhas[i], d.tam, contorno) : null;
    final (cx, cy) = d.centros[i];
    final o = Offset(cx - f.width / 2, cy - f.height / 2);
    itens.add((f, s, o));
    x0 = math.min(x0, o.dx - d.borda);
    y0 = math.min(y0, o.dy - d.borda);
    x1 = math.max(x1, o.dx + f.width + d.borda);
    y1 = math.max(y1, o.dy + f.height + d.borda);
  }
  final el = d.elipse;
  if (el != null) {
    final bw = math.max(2, d.tam ~/ 9).toDouble();
    x0 = math.min(x0, el[0] - bw);
    y0 = math.min(y0, el[1] - bw);
    x1 = math.max(x1, el[2] + bw);
    y1 = math.max(y1, el[3] + bw);
  }
  if (!x0.isFinite) return null;
  final lx = x0.floor() - 2, ly = y0.floor() - 2;
  final lw = x1.ceil() + 2 - lx, lh = y1.ceil() + 2 - ly;
  if (lw <= 0 || lh <= 0) return null;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.translate(-lx.toDouble(), -ly.toDouble());
  if (el != null) {
    final r = Rect.fromLTRB(el[0], el[1], el[2], el[3]);
    c.drawOval(r, Paint()..color = _cor(d.corElipse!));
    c.drawOval(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2, d.tam ~/ 9).toDouble()
          ..color = _cor(d.contornoElipse!));
  }
  for (final (f, s, o) in itens) {
    s?.paint(c, o);
    f.paint(c, o);
  }
  final img = await rec.endRecording().toImage(lw, lh);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  img.dispose();
  for (final (f, s, _) in itens) {
    f.dispose();
    s?.dispose();
  }
  if (bytes == null) return null;
  return Camada(lx, ly, lw, lh, bytes.buffer.asUint8List());
}

Future<List<Camada>> desenharCamadas(List<Desenho> ds) async {
  final out = <Camada>[];
  for (final d in ds) {
    final c = await desenharCamada(d);
    if (c != null) out.add(c);
  }
  return out;
}
