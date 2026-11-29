// Texto: idiomas, limpeza do OCR, onomatopeias, ordem de leitura.
// Porta direta do tradutor_manga.py v3.6 (mesmos limiares).
import 'dart:math' as math;

import 'dicionario.dart';
import 'modelos.dart';
import 'sfx_tabelas.dart';

class Idioma {
  final String codigo, nome, letras, junta;
  const Idioma(this.codigo, this.nome, this.letras, this.junta);
}

const idiomas = <String, Idioma>{
  'ko': Idioma('ko', 'Coreano (manhwa)', '가-힯ᄀ-ᇿ㄰-㆏', ' '),
  'ja': Idioma('ja', 'Japonês (mangá)',
      '぀-ヿㇰ-ㇿ一-鿿㐀-䶿ｦ-ﾟ', ''),
  'zh': Idioma('zh', 'Chinês simplificado (manhua)', '一-鿿㐀-䶿', ''),
  'zh-tw': Idioma('zh-tw', 'Chinês tradicional', '一-鿿㐀-䶿', ''),
  'en': Idioma('en', 'Inglês', '', ' '),
};
const destinos = <String, String>{'pt': 'Português', 'en': 'Inglês', 'es': 'Espanhol'};
const latino = 'A-Za-zÀ-ɏ';

final _reLetra = RegExp(r'\p{L}', unicode: true);
final _reAlnum = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _cacheRe = <String, RegExp>{};
RegExp _re(String p) => _cacheRe.putIfAbsent(p, () => RegExp(p));

List<String> _chars(String t) => t.runes.map(String.fromCharCode).toList();
bool _isAlpha(String c) => _reLetra.hasMatch(c);

/// Descarta lixo do OCR e recorta caixas que saem da página.
/// Idioma asiático que a escrita lida indica: 'ko' (hangul), 'ja' (kana) ou
/// 'zh' (só ideogramas); null = pouco texto asiático para dizer. Avisa
/// capítulo criado com o idioma errado (o OCR chinês não lê kana).
String? escritaProvavel(Iterable<String> textos) {
  var hangul = 0, kana = 0, han = 0;
  for (final t in textos) {
    for (final r in t.runes) {
      if ((r >= 0xAC00 && r <= 0xD7AF) || (r >= 0x1100 && r <= 0x11FF) || (r >= 0x3130 && r <= 0x318F)) {
        hangul++;
      } else if (r >= 0x3041 && r <= 0x30FA) {
        kana++;
      } else if ((r >= 0x4E00 && r <= 0x9FFF) || (r >= 0x3400 && r <= 0x4DBF)) {
        han++;
      }
    }
  }
  final total = hangul + kana + han;
  if (total < 6) return null;
  if (hangul > 0.5 * total) return 'ko';
  if (kana >= 0.15 * total) return 'ja';
  if (han > 0.85 * total) return 'zh';
  return null;
}

/// A escrita detectada combina com o idioma do capítulo? (zh-tw = chinês)
bool escritaCombina(String origem, String provavel) => origem == provavel || (provavel == 'zh' && origem.startsWith('zh'));

List<Linha> filtrarRuido(List<Linha> linhas, String idioma, int largura, int altura) {
  final esperado = _re('[${idiomas[idioma]!.letras}${latino}0-9]');
  final saida = <Linha>[];
  for (var l in linhas) {
    final x1 = math.max(0, l.x1), x2 = math.min(largura, l.x2);
    final y1 = math.max(0, l.y1), y2 = math.min(altura, l.y2);
    if (x2 <= x1 || y2 <= y1) continue;
    final w = x2 - x1, h = y2 - y1;
    if (w < 3 || h < 5 || w > largura * 0.98) continue;
    final cs = _chars(l.texto);
    final letras = cs.where(_reAlnum.hasMatch).toList();
    var texto = l.texto;
    if (letras.isNotEmpty) {
      final bons = letras.where(esperado.hasMatch).length;
      if (bons / letras.length < 0.5) continue;
      texto = cs.where((c) => !_reAlnum.hasMatch(c) || esperado.hasMatch(c)).join();
    }
    texto = texto.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).join(' ');
    if (texto.isNotEmpty) saida.add(Linha(x1, y1, x2, y2, texto, l.conf));
  }
  return saida;
}

bool textoPlausivel(String texto, String idioma) {
  final letras = _chars(texto).where(_isAlpha).toList();
  if (letras.isEmpty) return false;
  final esp = idiomas[idioma]!.letras;
  if (esp.isNotEmpty) {
    final n = _re('[$esp]').allMatches(texto).length;
    return n >= 1 && n >= 0.5 * letras.length;
  }
  final lat = letras.where((c) => _re('[$latino]').hasMatch(c)).length;
  return lat >= 3 && lat >= 0.7 * letras.length && RegExp('[aeiouyAEIOUY]').hasMatch(texto);
}

String limparOcr(String texto, String idioma) {
  final id = idiomas[idioma]!;
  var t = texto;
  if (idioma == 'en') t = t.replaceAll(RegExp(r'(?<![A-Za-z])\|(?![A-Za-z])'), 'I');
  t = t.replaceAll(RegExp(r'[|_]+'), id.junta.isNotEmpty ? ' ' : '');
  if (id.letras.isNotEmpty) {
    t = t.replaceAll(_re('(?<=[${id.letras}])\\s*[A-Za-z]\\s*(?=[${id.letras}])'), id.junta);
  }
  t = t.replaceAllMapped(RegExp(r'(\D)\1{3,}'), (m) => '${m[1]}${m[1]}${m[1]}');
  t = t.replaceAllMapped(RegExp(r'([~〜～])[~〜～]+'), (m) => m[1]!);
  return id.junta.isNotEmpty ? t.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).join(' ') : t.trim();
}

bool eMaiusculoTexto(String t) {
  final letras = _chars(t).where(_isAlpha).toList();
  return letras.length >= 2 && letras.where(eMaiuscula).length / letras.length > 0.8;
}

String caixaDeFrase(String t) {
  t = t.toLowerCase();
  t = t.replaceAllMapped(RegExp(r'(^|[.!?]\s+)([a-zà-ÿ])'), (m) => '${m[1]}${m[2]!.toUpperCase()}');
  t = t.replaceAll(RegExp(r'\bi\b'), 'I');
  return t;
}

/// Junta as linhas do grupo na ordem de leitura.
String montarOriginal(Grupo g, String idioma, [Dicionario? dic]) {
  var linhas = [...g.linhas];
  if (g.vertical) {
    linhas.sort((a, b) => a.x2 != b.x2 ? b.x2.compareTo(a.x2) : a.y1.compareTo(b.y1));
  } else {
    linhas.sort((a, b) => (a.y1 + a.y2).compareTo(b.y1 + b.y2));
    final ordenadas = <Linha>[];
    var i = 0;
    while (i < linhas.length) {
      final mesma = [linhas[i]];
      while (i + 1 < linhas.length &&
          (linhas[i + 1].centro.$2 - mesma[0].centro.$2).abs() < 0.5 * mesma[0].altura) {
        i++;
        mesma.add(linhas[i]);
      }
      mesma.sort((a, b) => a.x1.compareTo(b.x1));
      ordenadas.addAll(mesma);
      i++;
    }
    linhas = ordenadas;
  }
  final sep = idiomas[idioma]!.junta;
  var texto = '';
  for (final l in linhas) {
    final t = l.texto.trim();
    if (texto.isEmpty) {
      texto = t;
    } else if (texto.endsWith('-') && t.isNotEmpty && _isAlpha(t[0])) {
      texto += t;
    } else {
      texto += sep + t;
    }
  }
  if (sep.isNotEmpty) texto = texto.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).join(' ');
  texto = limparOcr(texto, idioma);
  if (idioma == 'en' && dic != null) texto = corrigirOcrIngles(texto, dic);
  if (idioma == 'en' && eMaiusculoTexto(texto)) texto = caixaDeFrase(texto);
  return texto;
}

final _tilAoFim = RegExp(r'[~〜～]+\s*$');

/// Texto como vai para o tradutor. Pontuação de scanlation confunde o
/// tradutor do aparelho (medido no celular: "Where am I?.." -> "Onde eu sou?",
/// "Where am I?" -> "Onde estou?"):
/// - "?.." / "!." / "?…" viram só "?" / "!"
/// - "~" (tom de voz) sai; [restaurarTraducao] devolve no fim
String textoParaTraducao(String t) {
  t = t.replaceAllMapped(RegExp(r'([?!？！])\s*[.…。]+'), (m) => m[1]!);
  t = t.replaceAll(RegExp(r'\s*[~〜～]+\s*'), ' ');
  return t.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).join(' ');
}

/// Devolve à tradução o que [textoParaTraducao] tirou do fim (o "~").
String restaurarTraducao(String original, String traducao) {
  if (_tilAoFim.hasMatch(original) && !_tilAoFim.hasMatch(traducao)) return '${traducao.trimRight()}~';
  return traducao;
}

bool valeTraduzir(String texto) {
  final cs = _chars(texto);
  final letras = cs.where((c) => _isAlpha(c) && !'ーｰ〜～ッっ'.contains(c)).length;
  final todas = cs.where(_isAlpha).toList();
  final soLixo = todas.isEmpty || (todas.length == 1 && RegExp('[A-Za-z]').hasMatch(todas[0]));
  return letras >= 1 && !soLixo;
}

const _sfxPorIdioma = {'ko': sfxKo, 'ja': sfxJa, 'zh': sfxZh, 'zh-tw': sfxZh, 'en': sfxEn};

String normalizarSfx(String texto, String idioma) {
  var t = texto.replaceAll(RegExp(r'[\s!?！？.…。・~〜～♪♡♥★☆、,\-—ー]+'), '');
  if (idioma == 'ja') {
    t = String.fromCharCodes(t.runes.map((c) => (c >= 0x3041 && c <= 0x3096) ? c + 0x60 : c));
    t = t.replaceAll('ッ', '').replaceAll('ｯ', '');
  } else if (idioma == 'en') {
    t = t.toLowerCase();
  }
  return t;
}

/// Tradução de onomatopeia pelo dicionário; null se não for uma; "" = manter.
String? traduzirSfx(String texto, String idioma, String destino) {
  final tabela = _sfxPorIdioma[idioma];
  if (tabela == null) return null;
  final t = normalizarSfx(texto, idioma);
  final tc = _chars(t);
  if (tc.isEmpty || tc.length > 12) return null;
  final dst = destino.split('-')[0].toLowerCase();
  final col = const {'pt': 0, 'en': 1, 'es': 2}[dst] ?? 1;
  if (idioma == 'en' && col == 1) return null;
  final exclama = (RegExp('[?？]').hasMatch(texto) ? '?' : '') + (RegExp('[!！]').hasMatch(texto) ? '!' : '');
  final riso = risoPorIdioma[idioma];
  if (riso != null && tc.length >= 2 && tc.every(riso.contains)) {
    return (risoSaida[dst] ?? 'HAHAHA') + exclama;
  }
  String? pegar(String k) {
    final v = tabela[k];
    if (v == null) return null;
    return v[col].isNotEmpty ? v[col] : v[0];
  }

  var s = pegar(t);
  if (s == null) {
    for (var n = 1; n <= math.min(4, tc.length ~/ 2); n++) {
      final u = tc.sublist(0, n).join();
      if (tc.length % n == 0 && u * (tc.length ~/ n) == t) {
        for (final k in const [3, 2]) {
          if (tabela[u * k] != null) {
            final v = pegar(u * k)!;
            return (v.isNotEmpty && exclama.isNotEmpty) ? v + exclama : v;
          }
        }
        final base = pegar(u);
        if (base != null) {
          s = base.isEmpty ? '' : List.filled(math.min(3, tc.length ~/ n), base).join('-');
          break;
        }
      }
    }
  }
  if (s == null) return null;
  if (s.isEmpty) return '';
  if (exclama.isNotEmpty && !(s.endsWith('!') || s.endsWith('?'))) s += exclama;
  return s;
}

/// Texto sobre a arte que vale traduzir (placa, legenda) e não onomatopeia.
bool pareceFrase(String texto, String idioma) {
  final esp = idiomas[idioma]!.letras;
  if (esp.isNotEmpty) {
    final n = _re('[$esp]').allMatches(texto).length;
    if (n < 5) return false;
    final t = _chars(normalizarSfx(texto, idioma));
    return t.toSet().length > math.max(2, t.length ~/ 3);
  }
  final palavras = _re('[$latino]+').allMatches(texto).map((m) => m[0]!).toList();
  return palavras.length >= 2 && palavras.fold<int>(0, (s, p) => s + p.length) >= 6;
}

/// Ordem de leitura (as falas vizinhas servem de contexto). Japonês: direita p/ esquerda.
List<Grupo> ordemDeLeitura(List<Grupo> grupos, String idioma) {
  final gs = [...grupos]
    ..sort((a, b) => a.caixa.$2 != b.caixa.$2 ? a.caixa.$2.compareTo(b.caixa.$2) : a.caixa.$1.compareTo(b.caixa.$1));
  if (idioma != 'ja' || gs.length < 2) return gs;
  final filas = <List<Grupo>>[];
  for (final g in gs) {
    final y1 = g.caixa.$2, y2 = g.caixa.$4;
    if (filas.isNotEmpty) {
      final f = filas.last;
      final fy1 = f.map((h) => h.caixa.$2).reduce(math.min);
      final fy2 = f.map((h) => h.caixa.$4).reduce(math.max);
      final sob = math.min(y2, fy2) - math.max(y1, fy1);
      if (sob > 0.5 * math.min(y2 - y1, fy2 - fy1)) {
        f.add(g);
        continue;
      }
    }
    filas.add([g]);
  }
  return [for (final f in filas) ...(f..sort((a, b) => b.caixa.$3.compareTo(a.caixa.$3)))];
}

String arrumarTraducao(String t, String original, String estilo, bool origemMaiuscula) {
  t = t.replaceAll('\n', ' ').split(RegExp(r'\s+')).where((p) => p.isNotEmpty).join(' ');
  t = t.replaceAllMapped(RegExp(r'\s+([,.!?;:…%])'), (m) => m[1]!);
  t = t.replaceAllMapped(RegExp(r'(^|\s)([¿¡("“])\s+'), (m) => '${m[1]}${m[2]}');
  t = t.replaceAllMapped(RegExp(r'\s+([)”»])'), (m) => m[1]!);
  t = t.replaceAll(RegExp(r'\.{4,}'), '...');
  t = t.replaceAllMapped(RegExp(r'([!?])\1{3,}'), (m) => '${m[1]}${m[1]}${m[1]}');
  if (!RegExp('["“”「『]').hasMatch(original) && t.length > 1 && '"“'.contains(t[0]) && '"”'.contains(t[t.length - 1])) {
    t = t.substring(1, t.length - 1).trim();
  }
  if (estilo == 'maiusculas' || (estilo == 'auto' && origemMaiuscula)) t = t.toUpperCase();
  return t.trim();
}

/// Tradução suspeita: sem letras, ou muito maior que o original.
bool traducaoSuspeita(String entrada, String saida, String idioma) {
  if (!_chars(saida).any(_isAlpha) && _chars(entrada).any(_isAlpha)) return true;
  final fator = idiomas[idioma]!.letras.isNotEmpty ? 6 : 4;
  return saida.length > fator * entrada.length + 20;
}
