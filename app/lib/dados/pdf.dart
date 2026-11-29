// Páginas de um PDF de mangá (uma imagem por página, como sai de scanner ou
// de "imagens para PDF"), sem PDFium: lê a árvore de páginas e devolve a
// maior imagem de cada uma — JPEG como está (DCTDecode) ou PNG montado a
// partir da imagem comprimida (FlateDecode, 8 bits, cinza/RGB). PDF só de
// texto/vetor não tem o que extrair (lista vazia).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;

import 'ccitt.dart';

class Ref {
  final int n;
  const Ref(this.n);
}

/// Leitor mínimo de objetos PDF (dicionário, lista, nome, número, referência).
class _Leitor {
  final Uint8List b;
  int i;
  _Leitor(this.b, [this.i = 0]);

  static bool _branco(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 0x09 || c == 0x0C || c == 0x00;
  static bool _delim(int c) => _branco(c) || '()<>[]{}/%'.codeUnits.contains(c);

  void pular() {
    while (i < b.length) {
      if (_branco(b[i])) {
        i++;
      } else if (b[i] == 0x25) {
        while (i < b.length && b[i] != 0x0A && b[i] != 0x0D) {
          i++;
        }
      } else {
        return;
      }
    }
  }

  String palavra() {
    final ini = i;
    while (i < b.length && !_delim(b[i])) {
      i++;
    }
    return latin1.decode(b.sublist(ini, i));
  }

  /// (texto) com parênteses aninhados e escapes, como bytes.
  Uint8List _literal() {
    final out = BytesBuilder();
    var nivel = 0;
    for (; i < b.length; i++) {
      final c = b[i];
      if (c == 0x5C && i + 1 < b.length) {
        final e = b[++i];
        const esc = {0x6E: 10, 0x72: 13, 0x74: 9, 0x62: 8, 0x66: 12};
        if (esc.containsKey(e)) {
          out.addByte(esc[e]!);
        } else if (e >= 0x30 && e <= 0x37) {
          var v = 0;
          var k = 0;
          while (k < 3 && i < b.length && b[i] >= 0x30 && b[i] <= 0x37) {
            v = v * 8 + b[i++] - 0x30;
            k++;
          }
          i--;
          out.addByte(v & 255);
        } else if (e == 0x0D || e == 0x0A) {
          if (e == 0x0D && i + 1 < b.length && b[i + 1] == 0x0A) i++;
        } else {
          out.addByte(e);
        }
        continue;
      }
      if (c == 0x28 && nivel++ == 0) continue;
      if (c == 0x29 && --nivel == 0) {
        i++;
        break;
      }
      out.addByte(c);
    }
    return out.toBytes();
  }

  Object? valor() {
    pular();
    if (i >= b.length) return null;
    final c = b[i];
    if (c == 0x3C && i + 1 < b.length && b[i + 1] == 0x3C) {
      i += 2;
      final d = <String, Object?>{};
      while (true) {
        pular();
        if (i >= b.length) return d;
        if (b[i] == 0x3E && i + 1 < b.length && b[i + 1] == 0x3E) {
          i += 2;
          return d;
        }
        final k = valor();
        if (k is! String || !k.startsWith('/')) return d; // dicionário estragado
        d[k] = valor();
      }
    }
    if (c == 0x5B) {
      i++;
      final l = <Object?>[];
      while (true) {
        pular();
        if (i >= b.length) return l;
        if (b[i] == 0x5D) {
          i++;
          return l;
        }
        l.add(valor());
      }
    }
    if (c == 0x2F) {
      i++;
      return '/${palavra()}';
    }
    if (c == 0x28) return _literal(); // strings viram bytes (paleta de cores)
    if (c == 0x3C) {
      final ini = ++i;
      while (i < b.length && b[i] != 0x3E) {
        i++;
      }
      return deHex(Uint8List.sublistView(b, ini, i++));
    }
    final w = palavra();
    if (w.isEmpty) {
      i++;
      return null;
    }
    final n = num.tryParse(w);
    if (n is int && n >= 0) {
      // "12 0 R" = referência
      final volta = i;
      pular();
      final g = palavra();
      pular();
      if (int.tryParse(g) != null && i < b.length && b[i] == 0x52 && (i + 1 >= b.length || _delim(b[i + 1]))) {
        i++;
        return Ref(n);
      }
      i = volta;
    }
    if (n != null) return n;
    return switch (w) { 'true' => true, 'false' => false, _ => null };
  }
}

class _Pdf {
  final Uint8List b;
  final objetos = <int, Object?>{};
  final fluxos = <int, (int, int)>{}; // objeto -> (início, fim) dos dados do stream
  _Pdf(this.b);

  Object? r(Object? v) {
    for (var n = 0; v is Ref && n < 32; n++) {
      v = objetos[v.n];
    }
    return v;
  }

  Uint8List? dados(int n) {
    final f = fluxos[n];
    return f == null ? null : Uint8List.sublistView(b, f.$1, f.$2);
  }

  void ler() {
    final texto = latin1.decode(b);
    for (final m in RegExp(r'(\d+)\s+(\d+)\s+obj\b').allMatches(texto)) {
      final n = int.parse(m[1]!);
      final l = _Leitor(b, m.end);
      final v = l.valor();
      objetos[n] = v;
      l.pular();
      if (v is Map && texto.startsWith('stream', l.i)) {
        var ini = l.i + 6;
        if (ini < b.length && b[ini] == 0x0D) ini++;
        if (ini < b.length && b[ini] == 0x0A) ini++;
        final len = r(v['/Length']);
        var fim = len is int ? ini + len : -1;
        if (fim < 0 || fim > b.length || !texto.startsWith('endstream', _pularBranco(fim))) {
          fim = texto.indexOf('endstream', ini);
          if (fim < 0) continue;
          while (fim > ini && (b[fim - 1] == 0x0A || b[fim - 1] == 0x0D)) {
            fim--;
          }
        }
        fluxos[n] = (ini, fim);
      }
    }
    // objetos guardados dentro de streams de objetos (PDF 1.5+)
    for (final e in [...fluxos.entries]) {
      final d = objetos[e.key];
      if (d is! Map || d['/Type'] != '/ObjStm') continue;
      try {
        final dec = _descomprimir(d, dados(e.key)!);
        final first = r(d['/First']) as int, qtd = r(d['/N']) as int;
        final cab = _Leitor(dec);
        final pares = <(int, int)>[];
        for (var k = 0; k < qtd; k++) {
          pares.add(((cab.valor() as num).toInt(), (cab.valor() as num).toInt()));
        }
        for (final (n, off) in pares) {
          objetos.putIfAbsent(n, () => _Leitor(dec, first + off).valor());
        }
      } catch (_) {}
    }
  }

  int _pularBranco(int i) {
    while (i < b.length && _Leitor._branco(b[i])) {
      i++;
    }
    return i;
  }

  Uint8List _descomprimir(Map d, Uint8List s) {
    final f = r(d['/Filter']);
    var dados = s;
    for (final nome in f == null ? const [] : (f is List ? f : [f])) {
      dados = switch (r(nome)) {
        '/FlateDecode' || '/Fl' => Uint8List.fromList(zlib.decode(dados)),
        '/ASCIIHexDecode' || '/AHx' => deHex(dados),
        '/ASCII85Decode' || '/A85' => deAscii85(dados),
        _ => throw const FormatException('filtro'),
      };
    }
    return dados;
  }

  /// Referências das imagens das páginas, na ordem (maior de cada página).
  List<int> imagensDasPaginas() {
    final raiz = RegExp(r'/Root\s+(\d+)\s+\d+\s+R').allMatches(latin1.decode(b)).lastOrNull;
    final cat = raiz == null ? null : r(Ref(int.parse(raiz[1]!)));
    final paginas = <(Map, Object?)>[]; // (página, recursos herdados)
    final vistos = <Object>{};
    void descer(Object? no, Object? recursos) {
      final d = r(no);
      if (d is! Map || !vistos.add(d)) return;
      final rec = d['/Resources'] ?? recursos;
      final kids = r(d['/Kids']);
      if (kids is List) {
        for (final k in kids) {
          descer(k, rec);
        }
      } else if (d['/Type'] == '/Page' || d.containsKey('/Contents')) {
        paginas.add((d, rec));
      }
    }

    if (cat is Map) descer(cat['/Pages'], null);
    final saida = <int>[];
    for (final (_, rec) in paginas) {
      final cands = <int>[];
      void imagens(Object? recursos, int nivel) {
        final xo = r((r(recursos) as Map?)?['/XObject']);
        if (xo is! Map) return;
        for (final v in xo.values) {
          if (v is! Ref) continue;
          final d = r(v);
          if (d is! Map) continue;
          if (d['/Subtype'] == '/Image') cands.add(v.n);
          if (d['/Subtype'] == '/Form' && nivel < 2) imagens(d['/Resources'], nivel + 1);
        }
      }

      try {
        imagens(rec, 0);
      } catch (_) {}
      if (cands.isEmpty) continue;
      cands.sort((x, y) => _area(y).compareTo(_area(x)));
      saida.add(cands.first);
    }
    if (saida.isNotEmpty) return saida;
    // sem árvore de páginas legível: as imagens na ordem dos objetos
    return [
      for (final n in fluxos.keys.toList()..sort())
        if ((objetos[n] as Map?)?['/Subtype'] == '/Image' && _area(n) >= 100 * 100) n
    ];
  }

  int _area(int n) {
    final d = objetos[n] as Map;
    final w = r(d['/Width']), h = r(d['/Height']);
    return w is num && h is num ? (w * h).toInt() : 0;
  }

  /// A imagem como arquivo (JPEG ou PNG); null = formato que não sei ler
  /// (JPEG 2000, JBIG2, LZW, fax Grupo 3 2D).
  Uint8List? imagem(int n) {
    final d = objetos[n];
    final s = dados(n);
    if (d is! Map || s == null) return null;
    final f = r(d['/Filter']);
    final filtros = f == null ? const [] : (f is List ? [for (final x in f) r(x)] : [f]);
    final p = r(d['/DecodeParms']);
    final parms = p is List ? [for (final x in p) r(x)] : [p];
    final w = r(d['/Width']), h = r(d['/Height']);
    if (w is! int || h is! int || w <= 0 || h <= 0) return null;
    final mascara = r(d['/ImageMask']) == true;
    final bpc = mascara ? 1 : (r(d['/BitsPerComponent']) ?? 8);
    if (bpc is! int || !const {1, 2, 4, 8}.contains(bpc)) return null;
    // cor: componentes e, se houver, a paleta (RGB)
    final (comp, paleta, cmyk) = mascara ? (1, null, false) : _cor(r(d['/ColorSpace']));
    if (comp == 0) return null;
    Uint8List buf = s;
    for (var k = 0; k < filtros.length; k++) {
      final parm = k < parms.length ? parms[k] : null;
      switch (filtros[k]) {
        case '/DCTDecode' || '/DCT':
          return k == filtros.length - 1 ? buf : null; // JPEG como está
        case '/FlateDecode' || '/Fl':
          buf = Uint8List.fromList(zlib.decode(buf));
          final pred = parm is Map ? r(parm['/Predictor']) : null;
          if (pred is int && pred >= 10) {
            final cores = parm is Map ? (r(parm['/Colors']) as int? ?? comp) : comp;
            final bits = parm is Map ? (r(parm['/BitsPerComponent']) as int? ?? bpc) : bpc;
            final cols = parm is Map ? (r(parm['/Columns']) as int? ?? w) : w;
            buf = desfazerPreditorPng(buf, cores * bits, cols);
          } else if (pred is int && pred > 1) {
            return null; // preditor TIFF: raro
          }
        case '/ASCIIHexDecode' || '/AHx':
          buf = deHex(buf);
        case '/ASCII85Decode' || '/A85':
          buf = deAscii85(buf);
        case '/CCITTFaxDecode' || '/CCF':
          // fax (escaneado em preto e branco): sai 1 bit, preto = 0
          int? p(String k) => parm is Map ? r(parm[k]) as int? : null;
          final fax = decodificarCcitt(buf,
              colunas: p('/Columns') ?? 1728,
              linhas: p('/Rows') ?? h,
              k: p('/K') ?? 0,
              pretoE1: parm is Map && r(parm['/BlackIs1']) == true,
              alinhado: parm is Map && r(parm['/EncodedByteAlign']) == true);
          if (fax == null || (p('/Columns') ?? 1728) != w || bpc != 1) return null;
          buf = fax;
        default:
          return null;
      }
    }
    final porLinha = (w * comp * bpc + 7) ~/ 8;
    if (buf.length < porLinha * h) return null;
    // /Decode [1 0]: cores invertidas (máscara 1 bit: 0 = tinta preta, como o PNG)
    final dec = r(d['/Decode']);
    final inverter = dec is List && dec.length >= 2 && dec[0] is num && dec[1] is num && (dec[0] as num) > (dec[1] as num);
    Uint8List linhas(Uint8List cru, int bytes) {
      final out = Uint8List(h * (bytes + 1));
      for (var y = 0; y < h; y++) {
        out.setRange(y * (bytes + 1) + 1, (y + 1) * (bytes + 1), cru, y * porLinha);
      }
      return out;
    }

    if (cmyk) {
      if (bpc != 8) return null;
      final rgb = Uint8List(w * h * 3);
      for (var i = 0; i < w * h; i++) {
        final k = 255 - buf[i * 4 + 3];
        for (var c = 0; c < 3; c++) {
          rgb[i * 3 + c] = (255 - buf[i * 4 + c]) * k ~/ 255;
        }
      }
      return montarPng(w, h, 2, Uint8List.fromList(zlib.encode(_comFiltro(rgb, w * 3, h))));
    }
    if (inverter && paleta == null) {
      buf = Uint8List.fromList(buf);
      for (var i = 0; i < porLinha * h; i++) {
        buf[i] = 255 - buf[i];
      }
    }
    final idat = Uint8List.fromList(zlib.encode(linhas(buf, porLinha)));
    if (paleta != null) return montarPng(w, h, 3, idat, profundidade: bpc, paleta: paleta);
    if (comp == 3) return bpc == 8 ? montarPng(w, h, 2, idat) : null;
    return montarPng(w, h, 0, idat, profundidade: bpc);
  }

  Uint8List _comFiltro(Uint8List cru, int bytes, int h) {
    final out = Uint8List(h * (bytes + 1));
    for (var y = 0; y < h; y++) {
      out.setRange(y * (bytes + 1) + 1, (y + 1) * (bytes + 1), cru, y * bytes);
    }
    return out;
  }

  /// (componentes, paleta RGB se Indexed, é CMYK); componentes 0 = não sei.
  (int, Uint8List?, bool) _cor(Object? cs) {
    if (cs is List && cs.isNotEmpty) {
      switch (cs.first) {
        case '/ICCBased':
          final n = r((r(cs[1]) as Map?)?['/N']);
          return (n is int ? n : 0, null, n == 4);
        case '/Indexed' || '/I':
          if (cs.length < 4) return (0, null, false);
          final (base, _, cmyk) = _cor(r(cs[1]));
          final hival = r(cs[2]);
          var tab = r(cs[3]);
          if (tab is Ref) tab = null;
          if (cs[3] is Ref) {
            final num_ = (cs[3] as Ref).n;
            final dd = objetos[num_];
            final ss = dados(num_);
            if (dd is Map && ss != null) {
              try {
                tab = _descomprimir(dd, ss);
              } catch (_) {
                return (0, null, false);
              }
            }
          }
          if (tab is! Uint8List || hival is! int || base == 0) return (0, null, false);
          final n = hival + 1;
          final pal = Uint8List(n * 3);
          for (var k = 0; k < n && (k + 1) * base <= tab.length; k++) {
            if (base == 1) {
              pal.fillRange(k * 3, k * 3 + 3, tab[k]);
            } else if (base == 3) {
              pal.setRange(k * 3, k * 3 + 3, tab, k * 3);
            } else if (cmyk) {
              final kk = 255 - tab[k * 4 + 3];
              for (var c = 0; c < 3; c++) {
                pal[k * 3 + c] = (255 - tab[k * 4 + c]) * kk ~/ 255;
              }
            }
          }
          return (1, pal, false);
        case '/CalRGB':
          return (3, null, false);
        case '/CalGray':
          return (1, null, false);
      }
      return (0, null, false);
    }
    return switch (cs) {
      '/DeviceRGB' || '/RGB' => (3, null, false),
      '/DeviceGray' || '/G' || null => (1, null, false),
      '/DeviceCMYK' || '/CMYK' => (4, null, true),
      _ => (0, null, false),
    };
  }
}

/// Desfaz o preditor PNG (linhas com o byte de filtro na frente).
Uint8List desfazerPreditorPng(Uint8List d, int bitsPorPixel, int colunas) {
  final bpp = (bitsPorPixel + 7) ~/ 8;
  final linha = (colunas * bitsPorPixel + 7) ~/ 8;
  final h = d.length ~/ (linha + 1);
  final out = Uint8List(h * linha);
  for (var y = 0; y < h; y++) {
    final t = d[y * (linha + 1)];
    final src = y * (linha + 1) + 1, dst = y * linha, ant = dst - linha;
    for (var x = 0; x < linha; x++) {
      final a = x >= bpp ? out[dst + x - bpp] : 0;
      final b = y > 0 ? out[ant + x] : 0;
      final c = (x >= bpp && y > 0) ? out[ant + x - bpp] : 0;
      final v = d[src + x];
      out[dst + x] = switch (t) {
        1 => v + a,
        2 => v + b,
        3 => v + ((a + b) >> 1),
        4 => v + _paeth(a, b, c),
        _ => v,
      } & 255;
    }
  }
  return out;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs(), pb = (p - b).abs(), pc = (p - c).abs();
  return pa <= pb && pa <= pc ? a : (pb <= pc ? b : c);
}

Uint8List deHex(Uint8List t) {
  final out = BytesBuilder();
  int? alto;
  for (final c in t) {
    final v = c >= 0x30 && c <= 0x39
        ? c - 0x30
        : (c >= 0x41 && c <= 0x46 ? c - 55 : (c >= 0x61 && c <= 0x66 ? c - 87 : (c == 0x3E ? -2 : -1)));
    if (v == -2) break;
    if (v < 0) continue;
    if (alto == null) {
      alto = v;
    } else {
      out.addByte(alto * 16 + v);
      alto = null;
    }
  }
  if (alto != null) out.addByte(alto * 16);
  return out.toBytes();
}

Uint8List deAscii85(Uint8List t) {
  final out = BytesBuilder();
  final grupo = <int>[];
  void soltar(int n) {
    var v = 0;
    for (var k = 0; k < 5; k++) {
      v = v * 85 + (k < grupo.length ? grupo[k] : 84);
    }
    for (var k = 0; k < n; k++) {
      out.addByte((v >> (24 - 8 * k)) & 255);
    }
    grupo.clear();
  }

  for (var i = 0; i < t.length; i++) {
    final c = t[i];
    if (c == 0x7E) break; // ~>
    if (c == 0x7A && grupo.isEmpty) {
      out.add(const [0, 0, 0, 0]);
      continue;
    }
    if (c < 0x21 || c > 0x75) continue;
    grupo.add(c - 0x21);
    if (grupo.length == 5) soltar(4);
  }
  if (grupo.isNotEmpty) soltar(grupo.length - 1);
  return out.toBytes();
}

/// PNG a partir do IDAT pronto (zlib das linhas com filtro). [tipoCor]: 0 =
/// cinza, 2 = RGB, 3 = paleta ([paleta] RGB).
Uint8List montarPng(int w, int h, int tipoCor, Uint8List idat, {int profundidade = 8, Uint8List? paleta}) {
  final out = BytesBuilder();
  out.add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  void bloco(String tipo, List<int> dados) {
    final cab = ByteData(4)..setUint32(0, dados.length);
    out.add(cab.buffer.asUint8List());
    final corpo = [...tipo.codeUnits, ...dados];
    out.add(corpo);
    final crc = ByteData(4)..setUint32(0, getCrc32(corpo));
    out.add(crc.buffer.asUint8List());
  }

  final ihdr = ByteData(13)
    ..setUint32(0, w)
    ..setUint32(4, h)
    ..setUint8(8, profundidade)
    ..setUint8(9, tipoCor);
  bloco('IHDR', ihdr.buffer.asUint8List());
  if (paleta != null) bloco('PLTE', paleta);
  bloco('IDAT', idat);
  bloco('IEND', const []);
  return out.toBytes();
}

/// Uma imagem por página, na ordem das páginas. [FormatException] se não
/// for PDF; lista vazia se não houver imagem que dê para extrair.
List<Uint8List> imagensDoPdf(Uint8List bytes) {
  if (bytes.length < 8 || latin1.decode(bytes.sublist(0, 5)) != '%PDF-') {
    throw const FormatException('não é um PDF');
  }
  final pdf = _Pdf(bytes)..ler();
  return [for (final n in pdf.imagensDasPaginas()) ?pdf.imagem(n)];
}
