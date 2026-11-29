// Medidas da fonte lidas direto do .ttf (cmap, hmtx, hhea, OS/2).
// Assim a diagramação roda no isolate de trabalho, sem dart:ui.
import 'dart:math' as math;
import 'dart:typed_data';

class Medidor {
  final Map<int, int> _avanco; // código -> avanço em unidades da fonte
  final int upm, ascender, descender;
  final double capRatio; // altura do 'H' / tamanho
  final int _padrao;

  Medidor._(this._avanco, this.upm, this.ascender, this.descender, this.capRatio, this._padrao);

  /// Fonte sem arquivo (testes): larguras aproximadas de fonte de quadrinho.
  factory Medidor.aproximado() {
    final av = <int, int>{};
    for (var c = 32; c < 0x250; c++) {
      av[c] = c == 32 ? 260 : (c >= 0x41 && c <= 0x5a ? 640 : 540);
    }
    for (final c in 'iIl.,:;!|\''.runes) {
      av[c] = 260;
    }
    for (final c in 'mwMW'.runes) {
      av[c] = 820;
    }
    return Medidor._(av, 1000, 900, 250, 0.70, 560);
  }

  factory Medidor.deTtf(Uint8List b) {
    final bd = ByteData.sublistView(b);
    final nTab = bd.getUint16(4);
    final tab = <String, int>{};
    for (var i = 0; i < nTab; i++) {
      final o = 12 + 16 * i;
      tab[String.fromCharCodes(b.sublist(o, o + 4))] = bd.getUint32(o + 8);
    }
    final upm = bd.getUint16(tab['head']! + 18);
    final hh = tab['hhea']!;
    final asc = bd.getInt16(hh + 4), desc = bd.getInt16(hh + 6).abs();
    final nMet = bd.getUint16(hh + 34);
    final hm = tab['hmtx']!;
    int avancoGlifo(int g) => bd.getUint16(hm + 4 * math.min(g, nMet - 1));
    var cap = 0.70;
    final os2 = tab['OS/2'];
    if (os2 != null && bd.getUint16(os2) >= 2) {
      final c = bd.getInt16(os2 + 88);
      if (c > 0) cap = (c / upm).clamp(0.5, 0.9);
    }
    final glifos = _lerCmap(bd, tab['cmap']!);
    final av = <int, int>{for (final e in glifos.entries) e.key: avancoGlifo(e.value)};
    return Medidor._(av, upm, asc, desc, cap, av[0x6e] ?? (upm * 0.55).round());
  }

  static Map<int, int> _lerCmap(ByteData bd, int cmap) {
    final n = bd.getUint16(cmap + 2);
    int? f4, f12;
    for (var i = 0; i < n; i++) {
      final p = bd.getUint16(cmap + 4 + 8 * i), e = bd.getUint16(cmap + 6 + 8 * i);
      final off = cmap + bd.getUint32(cmap + 8 + 8 * i);
      final fmt = bd.getUint16(off);
      if (fmt == 12 && (p == 3 || p == 0)) f12 = off;
      if (fmt == 4 && ((p == 3 && e == 1) || p == 0)) f4 = off;
    }
    final m = <int, int>{};
    if (f12 != null) {
      final ng = bd.getUint32(f12 + 12);
      for (var i = 0; i < ng; i++) {
        final o = f12 + 16 + 12 * i;
        final ini = bd.getUint32(o), fim = bd.getUint32(o + 4), g0 = bd.getUint32(o + 8);
        for (var c = ini; c <= fim && c < 0x30000; c++) {
          m[c] = g0 + c - ini;
        }
      }
      return m;
    }
    if (f4 == null) return m;
    final seg = bd.getUint16(f4 + 6) ~/ 2;
    final ends = f4 + 14, starts = ends + 2 * seg + 2, deltas = starts + 2 * seg, ranges = deltas + 2 * seg;
    for (var s = 0; s < seg; s++) {
      final fim = bd.getUint16(ends + 2 * s), ini = bd.getUint16(starts + 2 * s);
      final delta = bd.getInt16(deltas + 2 * s), ro = bd.getUint16(ranges + 2 * s);
      for (var c = ini; c <= fim && c != 0xFFFF; c++) {
        int g;
        if (ro == 0) {
          g = (c + delta) & 0xFFFF;
        } else {
          final gi = ranges + 2 * s + ro + 2 * (c - ini);
          g = bd.getUint16(gi);
          if (g != 0) g = (g + delta) & 0xFFFF;
        }
        if (g != 0) m[c] = g;
      }
    }
    return m;
  }

  bool tem(int c) => c == 32 || c == 0xa0 || _avanco.containsKey(c);

  double largura(int s, String t) {
    var u = 0;
    for (final c in t.runes) {
      u += _avanco[c == 0xa0 ? 32 : c] ?? _padrao;
    }
    return s * u / upm;
  }

  int alturaLinha(int s) => math.max((s * 1.08).round(), ((ascender + descender) / upm * s * 0.95).round());
  int tamanhoParaMaiuscula(double alt) => (alt / capRatio).round();

  static const _trocas = {
    '“': '"', '”': '"', '„': '"', '‘': "'", '’': "'", '…': '...', '—': '-', '–': '-',
    '～': '~', '〜': '~', '！': '!', '？': '?', '，': ',', '。': '.', '：': ':', '；': ';',
    '（': '(', '）': ')', '♡': '♥', '　': ' ', '「': '"', '」': '"', '『': '"', '』': '"',
    '・': '·', '♪': '~', '★': '*', '☆': '*', '♥': '<3',
  };

  /// Troca caracteres que a fonte não desenha (senão viram quadradinhos).
  String limpar(String texto) {
    final sb = StringBuffer();
    for (final c in texto.runes) {
      if (tem(c)) {
        sb.writeCharCode(c);
        continue;
      }
      String? ch = _trocas[String.fromCharCode(c)];
      for (var i = 0; i < 3 && ch != null; i++) {
        if (ch.runes.every(tem)) {
          sb.write(ch);
          break;
        }
        ch = _trocas[ch];
      }
    }
    return sb.toString();
  }
}
