// Correção de erros típicos do OCR em inglês, antes de traduzir.
//
// Medido num capítulo real: "difpicult", "bepore", "wretehed", "Welconme",
// "Ilike", "hungryi", "hypogrisy" chegavam assim ao tradutor e estragavam a
// frase toda. Só troca palavra que NÃO existe por uma que existe, usando as
// confusões que o OCR comete (p↔f, e↔c, nm→m...). Palavra que existe nunca muda.
import 'dart:typed_data';

/// Lista de palavras ordenada (bytes, uma por linha) com busca binária:
/// ~5 MB para 370 mil palavras (um `Set<String>` gastaria ~30 MB).
class Dicionario {
  final Uint8List _b;
  final Int32List _ini;

  Dicionario._(this._b, this._ini);

  /// [texto]: palavras minúsculas em ordem de bytes, separadas por '\n'.
  factory Dicionario(Uint8List texto) {
    var n = 1;
    for (final c in texto) {
      if (c == 10) n++;
    }
    final ini = Int32List(n + 1);
    var k = 1;
    for (var i = 0; i < texto.length; i++) {
      if (texto[i] == 10) ini[k++] = i + 1;
    }
    ini[n] = texto.length + 1;
    return Dicionario._(texto, ini);
  }

  factory Dicionario.dePalavras(Iterable<String> palavras) {
    final ws = palavras.map((w) => w.toLowerCase()).toSet().toList()..sort();
    return Dicionario(Uint8List.fromList(ws.join('\n').codeUnits));
  }

  int get tamanho => _ini.length - 1;

  bool tem(String palavra) {
    final w = palavra.toLowerCase().codeUnits;
    var lo = 0, hi = tamanho - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final c = _comparar(mid, w);
      if (c == 0) return true;
      if (c < 0) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return false;
  }

  int _comparar(int i, List<int> w) {
    final a = _ini[i], fim = _ini[i + 1] - 1;
    final n = fim - a;
    for (var j = 0; j < n && j < w.length; j++) {
      final d = _b[a + j] - w[j];
      if (d != 0) return d;
    }
    return n - w.length;
  }
}

/// Trocas que o OCR comete em letra de quadrinho (ordem = preferência).
/// Só as confiáveis: a↔o, h↔b, i↔l e e↔o foram testadas num capítulo real e
/// estragavam palavras de propósito (SAMA->SOMA, HAA->BAA, DOI->DOL).
const _confusoes = [
  ('nm', 'm'), ('rn', 'm'), ('cl', 'd'), ('vv', 'w'),
  ('p', 'f'), ('e', 'c'), ('c', 'e'), ('g', 'c'), ('r', 'x'),
  ('u', 'v'), ('v', 'y'), ('v', 'u'), ('0', 'o'), ('1', 'l'), ('5', 's'), ('n', 'm'),
];

String _comCaixa(String nova, String original) {
  if (original == original.toUpperCase() && original != original.toLowerCase()) return nova.toUpperCase();
  if (original[0] == original[0].toUpperCase() && original[0] != original[0].toLowerCase()) {
    return nova[0].toUpperCase() + nova.substring(1);
  }
  return nova;
}

/// Uma palavra que não existe -> a correção mais provável, ou null.
String? corrigirPalavra(String w, Dicionario dic) {
  final m = w.toLowerCase();
  if (m.length < 3 || dic.tem(m)) return null;
  for (final (de, para) in _confusoes) {
    // palavra curta: ambíguo demais, exceto "VOU" -> "YOU"
    if (m.length == 3 && de.length == 1 && !(de == 'v' && para == 'y')) continue;
    for (var i = m.indexOf(de); i >= 0; i = m.indexOf(de, i + 1)) {
      final c = m.substring(0, i) + para + m.substring(i + de.length);
      if (dic.tem(c)) return _comCaixa(c, w);
    }
  }
  // "Ilike" -> "I like" (o OCR grudou o pronome)
  if (m.startsWith('i') && m.length > 3 && dic.tem(m.substring(1))) {
    return '${_comCaixa('i', w)} ${_comCaixa(m.substring(1), w.substring(1))}';
  }
  return null;
}

/// Palavras de 2 letras que aparecem grudadas num "I" ("DOI PUT" -> "DO I PUT").
const _curtas = {
  'do', 'so', 'no', 'go', 'to', 'be', 'he', 'we', 'me', 'my', 'by', 'up', 'oh', 'ok', 'if', 'is', 'it', 'in', //
  'on', 'or', 'an', 'as', 'at', 'am', 'us',
};

final _palavra = RegExp(r"[A-Za-z0-9]+(?:'[A-Za-z]+)?");

/// Corrige o texto inteiro (inglês). Palavras que existem ficam como estão.
String corrigirOcrIngles(String texto, Dicionario dic) {
  final sb = StringBuffer();
  var pos = 0;
  for (final mt in _palavra.allMatches(texto)) {
    sb.write(texto.substring(pos, mt.start));
    pos = mt.end;
    final w = mt[0]!;
    final m = w.toLowerCase();
    final antes = mt.start > 0 ? texto[mt.start - 1] : '';
    final depois = mt.end < texto.length ? texto[mt.end] : '';
    // colada a hífen: honorífico (angel-sama), som (haa-), palavra quebrada
    // na linha (conse-quences): não é palavra do dicionário de propósito
    if (antes == '-' || depois == '-' || RegExp(r'^\d+$').hasMatch(w)) {
      sb.write(w);
      continue;
    }
    // contrações com "v" lido como "u": I'UE -> I'VE, IUE -> I'VE
    if (m == 'iue' || m == "i'ue") {
      sb.write(_comCaixa("i've", w));
      continue;
    }
    if (w.contains("'")) {
      sb.write(m.endsWith("'ue") ? w.substring(0, w.length - 2) + _comCaixa('ve', w) : w);
      continue;
    }
    // "hungryi can" -> "hungry I can"; "doi put" -> "do I put"; "okayi!" -> "okay!"
    // (o OCR leu o "I" ou o "!" como um "i" grudado)
    final base = m.substring(0, m.length - 1);
    if (m.length >= 3 && m.endsWith('i') && !dic.tem(m) &&
        (m.length == 3 ? _curtas.contains(base) : dic.tem(base))) {
      final semI = w.substring(0, w.length - 1);
      final resto = texto.substring(mt.end);
      final seguido = RegExp(r'^\s+[A-Za-z]').hasMatch(resto);
      sb.write(seguido ? '$semI ${_comCaixa('i', w)}' : (resto.startsWith('!') ? semI : '$semI!'));
      continue;
    }
    if (m == 'ou' && !dic.tem('ou')) {
      sb.write(_comCaixa('you', w));
      continue;
    }
    sb.write(corrigirPalavra(w, dic) ?? w);
  }
  sb.write(texto.substring(pos));
  return sb.toString();
}
