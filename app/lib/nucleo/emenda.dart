// Balão dividido entre duas páginas (webtoon/manhwa fatiado): a metade de
// baixo da página k e a de cima da seguinte são uma frase só. Aqui a parte
// pura: achar as falas cortadas pela borda, parear as duas metades, juntar o
// texto para traduzir de uma vez e repartir a tradução entre as páginas.
import 'dart:math' as math;

import 'imagem.dart';
import 'modelos.dart';
import 'motor.dart';
import 'texto.dart';

/// Fala cortada pela borda da página. [x1]/[x2] em fração da largura (as duas
/// páginas podem ter larguras diferentes).
class Borda {
  final String texto;
  final bool embaixo;
  final double x1, x2;
  const Borda(this.texto, this.embaixo, this.x1, this.x2);

  List<Object> toJson() => [texto, embaixo, x1, x2];
  static Borda fromJson(List j) =>
      Borda(j[0] as String, j[1] as bool, (j[2] as num).toDouble(), (j[3] as num).toDouble());
}

/// Falas que continuam além da borda de cima ou de baixo: o texto está a até
/// 3 letras da borda e o caminho até ela é só o fundo da fala (sem contorno de
/// balão no meio), ou a região do balão toca a borda. Balão cortado nem sempre
/// é reconhecido como balão (o corte abre o contorno), por isso o caminho livre.
List<Borda> falasNaBorda(Analise a) {
  final img = a.img, w = img.w, h = img.h;
  final res = <Borda>[];
  for (final g in a.falas) {
    if (g.original.trim().isEmpty) continue;
    final (x1, y1, x2, y2) = g.caixa;
    final perto = 3 * g.alturaLetra;
    var cima = y1 <= perto && _livre(img, g.cor, x1, x2, 0, y1);
    var baixo = y2 >= h - perto && _livre(img, g.cor, x1, x2, y2, h);
    final r = g.regiao;
    if (g.tipo == 'balao' && r != null) {
      cima = cima || _tocaLinha(r, 0) || _tocaLinha(r, 1);
      baixo = baixo || _tocaLinha(r, h - 1) || _tocaLinha(r, h - 2);
    }
    if (cima == baixo) continue; // nenhuma, ou a fala ocupa a página toda
    // metade de cima que termina a frase não continua na outra página
    if (baixo && _terminaFrase(g.original)) continue;
    res.add(Borda(g.original, baixo, x1 / w, x2 / w));
  }
  return res;
}

bool _terminaFrase(String t) => RegExp(r'[.!?。！？…]["”’」』)）]*$').hasMatch(t.trim());

bool _tocaLinha(Regiao r, int y) {
  final ry = y - r.y0;
  if (ry < 0 || ry >= r.area.h) return false;
  for (var x = 0; x < r.area.w; x++) {
    if (r.area.at(x, ry)) return true;
  }
  return false;
}

/// ≥ 80% das colunas do texto, entre as linhas [ya, yb), só com a cor do fundo.
bool _livre(Img img, List<int> cor, int x1, int x2, int ya, int yb) {
  if (yb <= ya) return true;
  final passo = math.max(1, (x2 - x1) ~/ 24);
  var cols = 0, livres = 0;
  for (var x = math.max(0, x1); x < math.min(img.w, x2); x += passo) {
    cols++;
    var ok = true;
    for (var y = ya; y < yb && ok; y++) {
      final j = (y * img.w + x) * 3;
      final d = math.max((img.px[j] - cor[0]).abs(),
          math.max((img.px[j + 1] - cor[1]).abs(), (img.px[j + 2] - cor[2]).abs()));
      if (d > 40) ok = false;
    }
    if (ok) livres++;
  }
  return cols > 0 && livres >= 0.8 * cols;
}

/// Metade de baixo da página k com a de cima da seguinte: as que se sobrepõem
/// na horizontal (≥ 30% da mais estreita). Cada metade entra em um par só.
List<(Borda, Borda)> parear(List<Borda> daPagina, List<Borda> daSeguinte) {
  final baixo = daPagina.where((b) => b.embaixo).toList();
  final cima = daSeguinte.where((b) => !b.embaixo).toList();
  final pares = <(Borda, Borda, double)>[];
  for (final a in baixo) {
    for (final b in cima) {
      final sob = math.min(a.x2, b.x2) - math.max(a.x1, b.x1);
      final ref = math.min(a.x2 - a.x1, b.x2 - b.x1);
      if (ref > 0 && sob >= 0.3 * ref) pares.add((a, b, sob / ref));
    }
  }
  pares.sort((p, q) => q.$3.compareTo(p.$3));
  final usados = <Borda>{};
  final res = <(Borda, Borda)>[];
  for (final (a, b, _) in pares) {
    if (usados.contains(a) || usados.contains(b)) continue;
    usados..add(a)..add(b);
    res.add((a, b));
  }
  return res;
}

/// As duas metades como uma frase (sem espaço em japonês/chinês).
String juntarFalas(String a, String b, String idioma) => '${a.trim()}${idiomas[idioma]?.junta ?? ' '}${b.trim()}';

/// Reparte a tradução da frase inteira entre as duas páginas, proporcional ao
/// tamanho de cada metade no original, cortando no espaço mais perto. Uma
/// palavra só fica em cima e a de baixo recebe "…" (vazio deixaria o original).
(String, String) repartir(String traducao, String a, String b) {
  final t = traducao.trim();
  final la = a.replaceAll(RegExp(r'\s'), '').length, lb = b.replaceAll(RegExp(r'\s'), '').length;
  if (t.isEmpty || la + lb == 0) return (t, '');
  final alvo = (t.length * la / (la + lb)).round();
  final espacos = [for (var i = 0; i < t.length; i++) if (t[i] == ' ') i];
  if (espacos.isEmpty) return (t, '…'); // uma palavra só: fica na 1ª página
  final corte = espacos.reduce((p, q) => (p - alvo).abs() <= (q - alvo).abs() ? p : q);
  final p1 = t.substring(0, corte).trim(), p2 = t.substring(corte).trim();
  if (p1.isEmpty || p2.isEmpty) return (t, '…');
  return (p1, p2);
}
