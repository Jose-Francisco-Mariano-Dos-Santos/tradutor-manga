// Capítulos em pastas: orig/ (originais), ocr/ (cache do OCR por página),
// k_N.jpg (tiles traduzidos) e estado.json.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import '../nucleo/modelos.dart';
import '../nucleo/motor.dart';

const extensoesImagem = {'.png', '.jpg', '.jpeg', '.jfif', '.webp', '.bmp', '.gif'};
const estadosProntos = {'ok', 'sem_texto'};

List<Object> ordemNatural(String nome) => [
      for (final m in RegExp(r'(\d+)|(\D+)').allMatches(nome))
        m[1] != null ? int.parse(m[1]!) : m[2]!.toLowerCase()
    ];

int compararNatural(String a, String b) {
  final x = ordemNatural(a), y = ordemNatural(b);
  for (var i = 0; i < x.length && i < y.length; i++) {
    final p = x[i], q = y[i];
    final c = (p is int && q is int) ? p.compareTo(q) : p.toString().compareTo(q.toString());
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

String _ext(String nome) {
  final i = nome.lastIndexOf('.');
  return i < 0 ? '' : nome.substring(i).toLowerCase();
}

/// Largura x altura lidas só do cabeçalho (JPEG, PNG, WebP, GIF, BMP).
(int, int)? dimensoes(Uint8List b) {
  final bd = ByteData.sublistView(b);
  if (b.length > 24 && b[0] == 0x89 && b[1] == 0x50) return (bd.getUint32(16), bd.getUint32(20));
  if (b.length > 10 && b[0] == 0x47 && b[1] == 0x49) return (bd.getUint16(6, Endian.little), bd.getUint16(8, Endian.little));
  if (b.length > 26 && b[0] == 0x42 && b[1] == 0x4D) {
    return (bd.getInt32(18, Endian.little), bd.getInt32(22, Endian.little).abs());
  }
  if (b.length >= 30 && String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') {
    final tipo = String.fromCharCodes(b.sublist(12, 16));
    if (tipo == 'VP8 ') return (bd.getUint16(26, Endian.little) & 0x3fff, bd.getUint16(28, Endian.little) & 0x3fff);
    if (tipo == 'VP8L') {
      final v = bd.getUint32(21, Endian.little);
      return ((v & 0x3fff) + 1, ((v >> 14) & 0x3fff) + 1);
    }
    if (tipo == 'VP8X') {
      return ((b[24] | b[25] << 8 | b[26] << 16) + 1, (b[27] | b[28] << 8 | b[29] << 16) + 1);
    }
  }
  if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final m = b[i + 1];
      if ((m >= 0xC0 && m <= 0xCF) && m != 0xC4 && m != 0xC8 && m != 0xCC) {
        final h = bd.getUint16(i + 5), w = bd.getUint16(i + 7);
        return (w, h);
      }
      if (m == 0xD8 || m == 0x01 || (m >= 0xD0 && m <= 0xD7)) {
        i += 2;
        continue;
      }
      i += 2 + bd.getUint16(i + 2);
    }
  }
  return null;
}

/// Critérios de ordem da lista de capítulos (mesmos do script Python).
const ordens = {
  'auto': 'Automática (número do capítulo)',
  'nome': 'Nome do arquivo',
  'data': 'Ordem em que adicionei',
};

/// ("solo leveling", 12.0) de "Solo Leveling 12" / "solo_leveling_cap12.5.cbz".
(String, double)? numeroCapitulo(String texto) {
  final t = texto.trim().replaceFirst(RegExp(r'\.(cbz|zip|jpe?g|png|webp|gif|bmp)$', caseSensitive: false), '');
  final achados = RegExp(r'\d+(?:[.,]\d+)?').allMatches(t).toList();
  if (achados.isEmpty) return null;
  final m = achados.last;
  final serie = t
      .substring(0, m.start)
      .replaceAll(RegExp(r'[_\-.]+'), ' ')
      .replaceFirst(RegExp(r'\b(cap[ií]tulo|chapter|cap|ch|ep|epis[oó]dio)\.?\s*$', caseSensitive: false), '')
      .trim()
      .toLowerCase();
  return (serie, double.parse(m[0]!.replaceAll(',', '.')));
}

/// auto: obra e número do capítulo (do nome ou do arquivo); sem número, pela
/// data. nome: ordem natural do arquivo escolhido. data: ordem em que foram adicionados.
List<Capitulo> ordenarCapitulos(Iterable<Capitulo> caps, String modo) {
  int porData(Capitulo a, Capitulo b) => a.criado.compareTo(b.criado);
  int cmp(Capitulo a, Capitulo b) {
    switch (modo) {
      case 'data':
        return porData(a, b) != 0 ? porData(a, b) : compararNatural(a.nome, b.nome);
      case 'nome':
        final c = compararNatural(a.origem.isEmpty ? a.nome : a.origem, b.origem.isEmpty ? b.nome : b.origem);
        return c != 0 ? c : porData(a, b);
      default:
        final na = numeroCapitulo(a.nome) ?? numeroCapitulo(a.origem);
        final nb = numeroCapitulo(b.nome) ?? numeroCapitulo(b.origem);
        if (na == null || nb == null) {
          if (na != nb) return na == null ? 1 : -1; // com número primeiro
          return porData(a, b);
        }
        final c = na.$1.compareTo(nb.$1);
        if (c != 0) return c;
        final d = na.$2.compareTo(nb.$2);
        return d != 0 ? d : porData(a, b);
    }
  }

  return caps.toList()..sort(cmp);
}

class Capitulo {
  final Directory dir;
  late Config cfg;
  String status = 'fila'; // fila | processando | pronto | erro
  Map<String, String> paginas = {};
  Map<String, List<int>> dims = {};
  Map<String, int> tiles = {};
  Map<String, int> versao = {};
  double criado = 0;
  String origem = ''; // nome do arquivo escolhido (o .cbz ou a 1ª imagem)

  Capitulo(this.dir) {
    try {
      final j = jsonDecode(File('${dir.path}/estado.json').readAsStringSync()) as Map;
      cfg = Config.fromJson(j);
      status = j['status'] ?? 'pronto';
      paginas = (j['paginas'] as Map).cast<String, String>();
      dims = {for (final e in (j['dims'] as Map? ?? {}).entries) e.key as String: (e.value as List).cast<int>()};
      tiles = (j['tiles'] as Map? ?? {}).cast<String, int>();
      versao = (j['versao'] as Map? ?? {}).cast<String, int>();
      criado = (j['criado'] as num? ?? 0).toDouble();
      origem = j['origem'] as String? ?? '';
    } catch (_) {
      cfg = const Config();
    }
  }

  String get nome => dir.path.split(Platform.pathSeparator).last;
  List<String> get chaves => paginas.keys.toList()..sort();
  int get feitas => paginas.values.where((v) => v != 'pendente').length;
  int get falhas => paginas.values.where((v) => v.startsWith('falha')).length;
  bool get ativo => status == 'fila' || status == 'processando';

  File orig(String k) => File('${dir.path}/orig/$k.img');
  List<File> arquivosTraduzidos(String k) => [for (var i = 0; i < (tiles[k] ?? 0); i++) File('${dir.path}/${k}_$i.jpg')];

  List<Linha>? ocrSalvo(String k) {
    try {
      return [
        for (final l in jsonDecode(File('${dir.path}/ocr/$k.json').readAsStringSync()) as List) Linha.fromJson(l as Map)
      ];
    } catch (_) {
      return null;
    }
  }

  void salvarOcr(String k, List<Linha> linhas) {
    if (!dir.existsSync()) return; // capítulo apagado no meio: não recria a pasta
    Directory('${dir.path}/ocr').createSync();
    File('${dir.path}/ocr/$k.json').writeAsStringSync(jsonEncode([for (final l in linhas) l.toJson()]));
  }

  void salvar() {
    if (!dir.existsSync()) return;
    final tmp = File('${dir.path}/estado.json.tmp');
    tmp.writeAsStringSync(jsonEncode({
      ...cfg.toJson(),
      'status': status,
      'paginas': paginas,
      'dims': dims,
      'tiles': tiles,
      'versao': versao,
      'criado': criado,
      'origem': origem,
    }), flush: true);
    tmp.renameSync('${dir.path}/estado.json');
  }
}

/// Uma página a importar: nome e um jeito de ler os bytes.
class Entrada {
  final String nome;
  final Future<Uint8List> Function() ler;
  final String? caminho; // arquivo local (zip lido em fluxo, sem carregar tudo)
  Entrada(this.nome, this.ler, [this.caminho]);
}

class Biblioteca {
  final Directory raiz;
  Biblioteca(this.raiz) {
    raiz.createSync(recursive: true);
  }

  /// Uma instância por capítulo, compartilhada entre a tela e a esteira
  /// (antes cada tela relia o estado.json do disco a cada atualização).
  final _caps = <String, Capitulo>{};

  List<Capitulo> capitulos() {
    final vistos = <String>{};
    for (final d in raiz.listSync().whereType<Directory>()) {
      if (!File('${d.path}/estado.json').existsSync()) continue;
      final nome = d.path.split(Platform.pathSeparator).last;
      vistos.add(nome);
      _caps.putIfAbsent(nome, () => Capitulo(d));
    }
    _caps.removeWhere((k, _) => !vistos.contains(k));
    return _caps.values.toList()..sort((a, b) => b.criado.compareTo(a.criado));
  }

  Capitulo? capitulo(String nome) {
    capitulos();
    return _caps[nome];
  }

  /// Lista na ordem escolhida pelo usuário (salva em preferencias.json).
  List<Capitulo> ordenados() => ordenarCapitulos(capitulos(), ordem);

  String get ordem {
    try {
      final o = (jsonDecode(File('${raiz.path}/preferencias.json').readAsStringSync()) as Map)['ordem'];
      return ordens.containsKey(o) ? o as String : 'auto';
    } catch (_) {
      return 'auto';
    }
  }

  set ordem(String modo) {
    if (!ordens.containsKey(modo)) throw ArgumentError.value(modo, 'modo');
    File('${raiz.path}/preferencias.json').writeAsStringSync(jsonEncode({'ordem': modo}));
  }

  Config ultimaConfig() {
    try {
      return Config.fromJson(jsonDecode(File('${raiz.path}/ultima_config.json').readAsStringSync()) as Map);
    } catch (_) {
      return const Config();
    }
  }

  /// Cria o capítulo copiando as páginas (imagens soltas em ordem natural,
  /// depois o conteúdo de .zip/.cbz na ordem do arquivo).
  Future<Capitulo?> importar(String nome, List<Entrada> entradas, Config cfg) async {
    File('${raiz.path}/ultima_config.json').writeAsStringSync(jsonEncode(cfg.toJson()));
    // fontes preguiçosas: cada página é lida e gravada na hora (um .cbz de
    // centenas de MB nunca fica inteiro na memória)
    final soltas = <(String, Future<Uint8List?> Function())>[];
    final deZip = <(String, Future<Uint8List?> Function())>[];
    final abertos = <InputFileStream>[];
    for (final e in entradas) {
      final ext = _ext(e.nome);
      if (ext == '.zip' || ext == '.cbz') {
        Archive arq;
        if (e.caminho != null) {
          final fluxo = InputFileStream(e.caminho!);
          abertos.add(fluxo);
          arq = ZipDecoder().decodeStream(fluxo);
        } else {
          arq = ZipDecoder().decodeBytes(await e.ler());
        }
        final itens = arq.files
            .where((f) => f.isFile && extensoesImagem.contains(_ext(f.name)) && !f.name.contains('__MACOSX') &&
                !f.name.split('/').last.startsWith('.'))
            .toList()
          ..sort((a, b) => compararNatural(a.name, b.name));
        for (final f in itens) {
          deZip.add((f.name, () async => f.readBytes()));
        }
      } else if (extensoesImagem.contains(ext)) {
        soltas.add((e.nome, () async => await e.ler()));
      }
    }
    soltas.sort((a, b) => compararNatural(a.$1, b.$1));
    final todas = [...soltas, ...deZip];
    if (todas.isEmpty) return null;
    var base = nome.replaceAll(RegExp(r'[^\w\- ]', unicode: true), '').trim();
    if (base.isEmpty) base = 'Capítulo ${capitulos().length + 1}';
    if (base.length > 60) base = base.substring(0, 60).trim();
    var finalNome = base;
    for (var n = 2; Directory('${raiz.path}/$finalNome').existsSync(); n++) {
      finalNome = '$base ($n)';
    }
    final cap = Capitulo(Directory('${raiz.path}/$finalNome')..createSync());
    _caps[finalNome] = cap;
    Directory('${cap.dir.path}/orig').createSync();
    cap.cfg = cfg;
    cap.criado = DateTime.now().millisecondsSinceEpoch / 1000;
    cap.origem = ([for (final e in entradas) e.nome]..sort(compararNatural)).firstOrNull ?? '';
    final largura = todas.length < 1000 ? 3 : 5;
    var n = 0;
    for (final (_, ler) in todas) {
      final bytes = await ler();
      final d = bytes == null ? null : dimensoes(bytes);
      if (d == null) continue; // não é imagem
      final k = (++n).toString().padLeft(largura, '0');
      cap.orig(k).writeAsBytesSync(bytes!);
      cap.dims[k] = [d.$1, d.$2];
      cap.paginas[k] = 'pendente';
    }
    for (final f in abertos) {
      await f.close();
    }
    if (n == 0) {
      cap.dir.deleteSync(recursive: true);
      return null;
    }
    cap.status = 'fila';
    cap.salvar();
    return cap;
  }

  void apagar(Capitulo c) {
    _caps.remove(c.nome);
    if (c.dir.existsSync()) c.dir.deleteSync(recursive: true);
  }

  /// .cbz com as páginas traduzidas (originais onde não houver tradução).
  Future<File> exportarCbz(Capitulo c, Directory tmp) async {
    final destino = File('${tmp.path}/${c.nome}.cbz');
    final enc = ZipFileEncoder()..create(destino.path, level: 0); // JPEG já é comprimido
    var n = 0;
    for (final k in c.chaves) {
      final fs = c.arquivosTraduzidos(k).where((f) => f.existsSync()).toList();
      if (fs.isEmpty) {
        await enc.addFile(c.orig(k), '${(++n).toString().padLeft(4, '0')}${_extReal(c.orig(k))}');
      }
      for (final f in fs) {
        await enc.addFile(f, '${(++n).toString().padLeft(4, '0')}.jpg');
      }
    }
    await enc.close();
    return destino;
  }

  String _extReal(File f) {
    final b = f.openSync()..setPositionSync(0);
    final cab = b.readSync(4);
    b.closeSync();
    if (cab.length >= 2 && cab[0] == 0x89) return '.png';
    if (cab.length >= 4 && String.fromCharCodes(cab) == 'RIFF') return '.webp';
    return '.jpg';
  }
}
