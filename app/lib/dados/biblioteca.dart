// Capítulos em pastas: orig/ (originais), ocr/ (cache do OCR por página),
// k_N.jpg (tiles traduzidos) e estado.json.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive_io.dart';

import '../nucleo/modelos.dart';
import '../nucleo/motor.dart';
import 'indice.dart';
import 'pacote.dart';
import 'pdf.dart';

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

/// Compactados que viram capítulo (fora as imagens soltas).
const extensoesArquivo = {
  '.zip', '.cbz', '.epub', '.pdf', '.tar', '.cbt', //
  '.tar.gz', '.tgz', '.tar.bz2', '.tbz2', '.tbz', '.tar.xz', '.txz',
};

/// Maior PDF aceito (bytes).
const maxPdf = 200 * 1000 * 1000;

/// Sem biblioteca livre confiável no Flutter: mensagem clara em vez de "nada importado".
const extensoesSemSuporte = {'.rar', '.cbr', '.7z', '.cb7'};

/// Extensão com as duplas (".tar.gz").
String extensaoArquivo(String nome) {
  final n = nome.toLowerCase();
  for (final d in const ['.tar.gz', '.tar.bz2', '.tar.xz']) {
    if (n.endsWith(d)) return d;
  }
  return _ext(n);
}

class FormatoNaoSuportado implements Exception {
  final String mensagem;
  const FormatoNaoSuportado(this.mensagem);
  @override
  String toString() => mensagem;
}

String _motivoSemSuporte(String nome, String ext) => extensoesSemSuporte.contains(ext)
    ? '$nome: $ext não é suportado (converta para .zip ou .cbz)'
    : ext == '.pdf'
        ? '$nome: o PDF não tem páginas em imagem (PDF só de texto não dá para traduzir)'
        : '$nome: sem imagens';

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

/// Critérios de ordem das PÁGINAS de um capítulo enviado como imagens soltas.
const ordensPaginas = {
  'auto': 'Automática',
  'nome': 'Nome do arquivo',
  'data': 'Hora do download',
  'selecao': 'Ordem em que escolhi',
};

/// Dados de um arquivo escolhido, guardados para dar para reordenar depois.
class InfoArquivo {
  final String nome;
  final int? data; // milissegundos (modificação ≈ download); null = desconhecida
  final int selecao; // posição na seleção
  const InfoArquivo(this.nome, this.data, this.selecao);
  List<Object?> toJson() => [nome, data, selecao];
  factory InfoArquivo.fromJson(List j) => InfoArquivo(j[0] as String, j[1] as int?, j[2] as int);
}

final _nomeAleatorio = RegExp(r'[0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}|[0-9a-f]{16,}|^[0-9a-z_-]{20,}$', caseSensitive: false);

String _semExt(String n) {
  final b = n.split('/').last;
  final i = b.lastIndexOf('.');
  return i > 0 ? b.substring(0, i) : b;
}

/// O nome diz a ordem? Todos com número de página, números diferentes e
/// sem cara de nome aleatório (UUID/hash de site, que embaralha as páginas).
bool nomesTemOrdem(List<String> nomes) {
  if (nomes.length < 2) return true;
  final numeros = <String>{};
  for (final n in nomes) {
    final b = _semExt(n);
    if (_nomeAleatorio.hasMatch(b)) return false;
    final m = RegExp(r'\d+').allMatches(b).toList();
    if (m.isEmpty) return false;
    numeros.add(m.last[0]!.replaceFirst(RegExp(r'^0+(?=\d)'), ''));
  }
  return numeros.length == nomes.length;
}

/// Ordem das páginas: devolve os arquivos ordenados e o critério usado
/// (no 'auto': nome se ele tem ordem; senão hora do download; senão seleção).
(List<InfoArquivo>, String) ordenarPaginas(List<InfoArquivo> arqs, String modo) {
  var usado = modo;
  if (modo == 'auto') {
    final datas = {for (final a in arqs) a.data};
    usado = nomesTemOrdem([for (final a in arqs) a.nome])
        ? 'nome'
        : (!datas.contains(null) && datas.length == arqs.length ? 'data' : 'selecao');
  }
  int sel(InfoArquivo a, InfoArquivo b) => a.selecao.compareTo(b.selecao);
  final r = [...arqs];
  switch (usado) {
    case 'nome':
      r.sort((a, b) {
        final c = compararNatural(a.nome, b.nome);
        return c != 0 ? c : sel(a, b);
      });
    case 'data':
      r.sort((a, b) {
        final c = (a.data ?? 1 << 62).compareTo(b.data ?? 1 << 62);
        return c != 0 ? c : sel(a, b);
      });
    default:
      usado = 'selecao';
      r.sort(sel);
  }
  return (r, usado);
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
  Map<String, InfoArquivo> arquivos = {}; // página -> arquivo de onde veio
  String ordemPaginas = ''; // critério usado ('' = capítulo antigo, sem os dados)

  /// Problema que o usuário resolve (idioma trocado, página pequena demais); '' = nenhum.
  String alerta = '';

  /// Mesmo capítulo em aparelhos diferentes (compartilhar): o mesmo [id].
  String id = '';

  /// Última mudança (segundos); entre aparelhos, o mais recente vence.
  double modificado = 0;

  Capitulo(this.dir) {
    var lido = false;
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
      arquivos = {
        for (final e in (j['arquivos'] as Map? ?? {}).entries) e.key as String: InfoArquivo.fromJson(e.value as List)
      };
      ordemPaginas = j['ordemPaginas'] as String? ?? '';
      alerta = j['alerta'] as String? ?? '';
      id = j['id'] as String? ?? '';
      modificado = (j['modificado'] as num? ?? criado).toDouble();
      lido = true;
    } catch (_) {
      cfg = const Config();
    }
    if (id.isEmpty) {
      id = novoIdCapitulo();
      if (lido) salvar(tocar: false); // capítulo de antes da 1.9.0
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

  /// [tocar]: conta como mudança ([modificado] = agora). Falso ao receber
  /// de outro aparelho (fica com a data de lá).
  void salvar({bool tocar = true}) {
    if (!dir.existsSync()) return;
    if (tocar) modificado = DateTime.now().millisecondsSinceEpoch / 1000;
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
      'arquivos': {for (final e in arquivos.entries) e.key: e.value.toJson()},
      'ordemPaginas': ordemPaginas,
      if (alerta.isNotEmpty) 'alerta': alerta,
      'id': id,
      'modificado': modificado,
    }), flush: true);
    tmp.renameSync('${dir.path}/estado.json');
  }
}

/// 16 dígitos hexadecimais aleatórios.
String novoIdCapitulo() {
  final r = math.Random.secure();
  return [for (var i = 0; i < 8; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
}

/// Uma página a importar: nome e um jeito de ler os bytes.
class Entrada {
  final String nome;
  final Future<Uint8List> Function() ler;
  final String? caminho; // arquivo local (zip lido em fluxo, sem carregar tudo)
  final int? data; // modificação do arquivo original (≈ hora do download), ms
  Entrada(this.nome, this.ler, [this.caminho, this.data]);
}

class Biblioteca {
  final Directory raiz;

  /// Pastas, favoritos e lixeira (biblioteca.json).
  final Indice indice;

  Biblioteca(this.raiz, {DateTime Function()? agora})
      : indice = Indice(File('${raiz.path}/biblioteca.json'), agora: agora) {
    raiz.createSync(recursive: true);
  }

  /// Uma instância por capítulo, compartilhada entre a tela e a esteira
  /// (antes cada tela relia o estado.json do disco a cada atualização).
  final _caps = <String, Capitulo>{};

  List<Capitulo> capitulos() {
    final vistos = <String>{};
    for (final d in raiz.listSync().whereType<Directory>()) {
      final nome = d.path.split(Platform.pathSeparator).last;
      if (nome.startsWith('.') || !File('${d.path}/estado.json').existsSync()) continue;
      vistos.add(nome);
      _caps.putIfAbsent(nome, () => Capitulo(d));
    }
    _caps.removeWhere((k, _) => !vistos.contains(k));
    indice.sincronizar(vistos);
    return _caps.values.toList()..sort((a, b) => b.criado.compareTo(a.criado));
  }

  /// Fora da lixeira.
  List<Capitulo> visiveis() => [for (final c in capitulos()) if (!indice.naLixeira(c.nome)) c];

  Capitulo? capitulo(String nome) {
    capitulos();
    return _caps[nome];
  }

  /// Capítulos da pasta [pasta] (null = raiz) na ordem escolhida pelo
  /// usuário (salva em preferencias.json). [todas]: a biblioteca inteira.
  List<Capitulo> ordenados({String? pasta, bool todas = false}) => ordenarCapitulos(
      [for (final c in visiveis()) if (todas || indice.pastaDe(c.nome) == pasta) c], ordem);

  File _capaPropria(String pastaId) => File('${raiz.path}/.capas/$pastaId.img');

  /// Capa da pasta: a imagem escolhida ou a 1ª página do 1º capítulo de
  /// dentro (traduzida, se já houver). null = pasta vazia.
  File? capaDaPasta(Pasta p) {
    if (p.capaPropria && _capaPropria(p.id).existsSync()) return _capaPropria(p.id);
    final dentro = indice.capitulosEm(p.id).toSet();
    final caps = ordenarCapitulos([for (final c in visiveis()) if (dentro.contains(c.nome)) c], ordem);
    for (final c in caps) {
      final f = capaDoCapitulo(c);
      if (f != null) return f;
    }
    return null;
  }

  /// 1ª página do capítulo (traduzida, se já houver); null = sem páginas.
  File? capaDoCapitulo(Capitulo c) {
    if (c.chaves.isEmpty) return null;
    final k = c.chaves.first;
    final t = c.arquivosTraduzidos(k).firstOrNull;
    if (t != null && t.existsSync()) return t;
    return c.orig(k).existsSync() ? c.orig(k) : null;
  }

  /// Imagem escolhida como capa ([bytes] null = volta para a automática).
  void definirCapa(Pasta p, Uint8List? bytes) {
    if (bytes == null) {
      if (_capaPropria(p.id).existsSync()) _capaPropria(p.id).deleteSync();
    } else {
      _capaPropria(p.id)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes, flush: true);
    }
    indice.editarPasta(p.id, capaPropria: bytes != null);
  }

  /// .zip da pasta com as subpastas, um .cbz por capítulo ([pacote]: pacote
  /// do app, com originais e tradutor.json).
  Future<File> exportarZipPasta(String pastaId, Directory tmp, {bool pacote = false}) async {
    final raizPasta = indice.pastas[pastaId]!;
    final base = indice.caminho(pastaId).length - 1;
    final destino = File('${tmp.path}/${_nomeArquivo(raizPasta.nome)}.zip');
    final trabalho = Directory('${tmp.path}/zip_${DateTime.now().microsecondsSinceEpoch}')..createSync(recursive: true);
    final enc = ZipFileEncoder()..create(destino.path, level: 0);
    try {
      for (final nome in indice.capitulosEm(pastaId)) {
        final c = capitulo(nome);
        if (c == null) continue;
        final cbz = pacote ? await exportarPacote(this, c, trabalho) : await exportarCbz(c, trabalho);
        final pastas = indice.caminho(indice.pastaDe(nome)).skip(base).map((p) => _nomeArquivo(p.nome));
        await enc.addFile(cbz, '${pastas.join('/')}/${c.nome}.cbz');
        cbz.deleteSync();
      }
    } finally {
      await enc.close();
      trabalho.deleteSync(recursive: true);
    }
    return destino;
  }

  String _nomeArquivo(String n) {
    final s = n.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return s.isEmpty ? 'pasta' : s;
  }

  /// Apaga de vez os capítulos [nomes] (lixeira esvaziada).
  void apagarDeVez(Iterable<String> nomes) {
    for (final n in nomes.toList()) {
      final c = capitulo(n);
      if (c != null) apagar(c);
    }
    indice.esquecer(nomes);
  }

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
  /// depois o conteúdo de .zip/.cbz/.epub/.tar(.gz/.bz2/.xz)/.pdf na ordem
  /// do arquivo). Nada aproveitável e algum formato sem suporte (.rar, .7z,
  /// PDF só de texto): [FormatoNaoSuportado] com o motivo.
  /// [ordemPaginas]: critério para imagens soltas ([ordensPaginas]).
  Future<Capitulo?> importar(String nome, List<Entrada> entradas, Config cfg, {String ordemPaginas = 'auto'}) async {
    File('${raiz.path}/ultima_config.json').writeAsStringSync(jsonEncode(cfg.toJson()));
    // fontes preguiçosas: cada página é lida e gravada na hora (um .cbz de
    // centenas de MB nunca fica inteiro na memória)
    final soltas = <(InfoArquivo, Future<Uint8List?> Function())>[];
    final deZip = <(InfoArquivo, Future<Uint8List?> Function())>[];
    final abertos = <InputStream>[];
    final temporarios = <File>[];
    final ignorados = <String>[];
    void doArquivo(Archive arq, int i) {
      final itens = arq.files
          .where((f) => f.isFile && extensoesImagem.contains(_ext(f.name)) && !f.name.contains('__MACOSX') &&
              !f.name.split('/').last.startsWith('.'))
          .toList();
      // dentro do arquivo: pelo nome se ele tem ordem; senão, a ordem do próprio arquivo
      if (nomesTemOrdem([for (final f in itens) f.name])) {
        itens.sort((a, b) => compararNatural(a.name, b.name));
      }
      for (final (j, f) in itens.indexed) {
        deZip.add((InfoArquivo(f.name, f.lastModDateTime.millisecondsSinceEpoch, i * 100000 + j), () async => f.readBytes()));
      }
    }

    InputStream abrir(String caminho) {
      final f = InputFileStream(caminho);
      abertos.add(f);
      return f;
    }

    for (final (i, e) in entradas.indexed) {
      final ext = extensaoArquivo(e.nome);
      if (extensoesImagem.contains(ext)) {
        soltas.add((InfoArquivo(e.nome, e.data, i), () async => await e.ler()));
        continue;
      }
      if (!extensoesArquivo.contains(ext)) {
        ignorados.add(_motivoSemSuporte(e.nome, ext));
        continue;
      }
      final antes = deZip.length;
      try {
        if (ext == '.zip' || ext == '.cbz' || ext == '.epub') {
          doArquivo(e.caminho != null ? ZipDecoder().decodeStream(abrir(e.caminho!)) : ZipDecoder().decodeBytes(await e.ler()), i);
        } else if (ext == '.tar' || ext == '.cbt') {
          doArquivo(e.caminho != null ? TarDecoder().decodeStream(abrir(e.caminho!)) : TarDecoder().decodeBytes(await e.ler()), i);
        } else if (ext == '.pdf') {
          // lido inteiro (pico ≈ 3x o arquivo): acima disto o celular fica sem memória
          if (e.caminho != null && File(e.caminho!).lengthSync() > maxPdf) {
            ignorados.add('${e.nome}: PDF grande demais (mais de ${maxPdf ~/ 1000000} MB); divida em partes');
            continue;
          }
          final imgs = imagensDoPdf(e.caminho != null ? File(e.caminho!).readAsBytesSync() : await e.ler());
          for (final (j, img) in imgs.indexed) {
            deZip.add((InfoArquivo('${e.nome}#${(j + 1).toString().padLeft(4, '0')}', e.data, i * 100000 + j), () async => img));
          }
        } else {
          // .tar.gz/.tar.bz2/.tar.xz: descompacta para um .tar temporário
          // (centenas de MB não cabem na memória do celular)
          final tar = File('${raiz.path}/.importando_${DateTime.now().microsecondsSinceEpoch}_$i.tar');
          temporarios.add(tar);
          final entrada = e.caminho != null ? abrir(e.caminho!) : InputMemoryStream(await e.ler());
          final saida = OutputFileStream(tar.path);
          final ok = switch (ext) {
            '.tar.gz' || '.tgz' => GZipDecoder().decodeStream(entrada, saida),
            '.tar.xz' || '.txz' => XZDecoder().decodeStream(entrada, saida),
            _ => BZip2Decoder().decodeStream(entrada, saida),
          };
          await saida.close();
          if (!ok) throw const FormatException('compactação corrompida');
          doArquivo(TarDecoder().decodeStream(abrir(tar.path)), i);
        }
      } catch (_) {
        ignorados.add('${e.nome}: arquivo ilegível ou corrompido');
        continue;
      }
      if (deZip.length == antes) ignorados.add(_motivoSemSuporte(e.nome, ext));
    }
    final (ordenadas, usado) = ordenarPaginas([for (final s in soltas) s.$1], ordemPaginas);
    final lerDe = {for (final s in soltas) s.$1: s.$2};
    final todas = [for (final a in ordenadas) (a, lerDe[a]!), ...deZip];
    Future<void> fechar() async {
      for (final f in abertos) {
        await f.close();
      }
      for (final t in temporarios) {
        if (t.existsSync()) t.deleteSync();
      }
    }

    if (todas.isEmpty) {
      await fechar();
      if (ignorados.isNotEmpty) throw FormatoNaoSuportado(ignorados.join('\n'));
      return null;
    }
    final finalNome = nomeLivre(nome);
    final cap = Capitulo(Directory('${raiz.path}/$finalNome')..createSync());
    _caps[finalNome] = cap;
    Directory('${cap.dir.path}/orig').createSync();
    cap.cfg = cfg;
    cap.criado = DateTime.now().millisecondsSinceEpoch / 1000;
    cap.origem = ([for (final e in entradas) e.nome]..sort(compararNatural)).firstOrNull ?? '';
    final largura = todas.length < 1000 ? 3 : 5;
    var n = 0;
    for (final (info, ler) in todas) {
      final bytes = await ler();
      final d = bytes == null ? null : dimensoes(bytes);
      if (d == null) continue; // não é imagem
      final k = (++n).toString().padLeft(largura, '0');
      cap.orig(k).writeAsBytesSync(bytes!);
      cap.dims[k] = [d.$1, d.$2];
      cap.paginas[k] = 'pendente';
      cap.arquivos[k] = info;
    }
    cap.ordemPaginas = soltas.isEmpty ? 'arquivo' : usado;
    await fechar();
    if (ignorados.isNotEmpty) cap.alerta = 'Não importado: ${ignorados.join('; ')}';
    if (n == 0) {
      cap.dir.deleteSync(recursive: true);
      return null;
    }
    cap.status = 'fila';
    cap.salvar();
    return cap;
  }

  /// Nome de pasta válido e ainda não usado ("Nome (2)" se já houver).
  String nomeLivre(String nome) {
    var base = nome.replaceAll(RegExp(r'[^\w\- ]', unicode: true), '').trim();
    if (base.isEmpty) base = 'Capítulo ${capitulos().length + 1}';
    if (base.length > 60) base = base.substring(0, 60).trim();
    var finalNome = base;
    for (var n = 2; Directory('${raiz.path}/$finalNome').existsSync(); n++) {
      finalNome = '$base ($n)';
    }
    return finalNome;
  }

  /// Capítulo com este [id] (compartilhar), ou null.
  Capitulo? porId(String id) => capitulos().where((c) => c.id == id).firstOrNull;

  /// Põe [novo] (pasta pronta, fora da biblioteca) no lugar de [nome]
  /// (ou como capítulo novo). Pastas, favorito e lixeira ficam como estão.
  Capitulo instalar(Directory novo, String nome) {
    final destino = Directory('${raiz.path}/$nome');
    Directory? velho;
    if (destino.existsSync()) velho = destino.renameSync('${raiz.path}/.velho_${DateTime.now().microsecondsSinceEpoch}');
    novo.renameSync(destino.path);
    velho?.deleteSync(recursive: true);
    final c = Capitulo(destino);
    _caps[nome] = c;
    return c;
  }

  /// Restos de uma importação interrompida (app fechado no meio).
  void limparRestos() {
    for (final d in raiz.listSync().whereType<Directory>()) {
      final n = d.path.split(Platform.pathSeparator).last;
      if (n.startsWith('.recebendo_') || n.startsWith('.velho_')) d.deleteSync(recursive: true);
    }
  }

  /// Reordena as páginas de um capítulo já importado (sem importar de novo).
  /// Renomeia original, OCR e traduzidas juntos; nada é refeito.
  /// Devolve o critério usado; lança [StateError] em capítulo sem os dados
  /// dos arquivos (importado antes da 1.3.0).
  String reordenarPaginas(Capitulo c, String modo) {
    if (c.arquivos.length != c.paginas.length) {
      throw StateError('capítulo importado antes da versão 1.3.0: importe de novo para escolher a ordem');
    }
    final antigas = c.chaves;
    final porInfo = {for (final k in antigas) c.arquivos[k]!: k};
    final (ordenadas, usado) = ordenarPaginas([for (final k in antigas) c.arquivos[k]!], modo);
    final novaDe = {for (final (i, a) in ordenadas.indexed) porInfo[a]!: antigas[i]};
    // 1º tudo para nomes temporários, depois para os finais (sem colisão)
    final arquivosDe = <String, List<(File, String)>>{};
    for (final k in antigas) {
      final nk = novaDe[k]!;
      arquivosDe[k] = [
        (c.orig(k), '${c.dir.path}/orig/$nk.img'),
        (File('${c.dir.path}/ocr/$k.json'), '${c.dir.path}/ocr/$nk.json'),
        for (final (i, f) in c.arquivosTraduzidos(k).indexed) (f, '${c.dir.path}/${nk}_$i.jpg'),
      ];
    }
    final temporarios = <(File, String)>[];
    for (final lista in arquivosDe.values) {
      for (final (f, destino) in lista) {
        if (f.existsSync()) temporarios.add((f.renameSync('${f.path}.reordenando'), destino));
      }
    }
    for (final (f, destino) in temporarios) {
      f.renameSync(destino);
    }
    Map<String, T> remap<T>(Map<String, T> m) => {for (final e in m.entries) novaDe[e.key] ?? e.key: e.value};
    c.paginas = remap(c.paginas);
    c.dims = remap(c.dims);
    c.tiles = remap(c.tiles);
    c.arquivos = remap(c.arquivos);
    // toda página muda de versão: o leitor não mostra a imagem velha do cache
    final antes = c.versao;
    c.versao = {for (final k in c.paginas.keys) k: (antes[k] ?? 0) + 1};
    c.ordemPaginas = usado;
    c.salvar();
    return usado;
  }

  void apagar(Capitulo c) {
    _caps.remove(c.nome);
    if (c.dir.existsSync()) c.dir.deleteSync(recursive: true);
    indice.esquecer([c.nome]);
  }

  /// .cbz com as páginas traduzidas (originais onde não houver tradução).
  Future<File> exportarCbz(Capitulo c, Directory tmp) async {
    final destino = File('${tmp.path}/${c.nome}.cbz');
    final enc = ZipFileEncoder()..create(destino.path, level: 0); // JPEG já é comprimido
    var n = 0;
    for (final k in c.chaves) {
      final fs = c.arquivosTraduzidos(k).where((f) => f.existsSync()).toList();
      if (fs.isEmpty) {
        await enc.addFile(c.orig(k), '${(++n).toString().padLeft(4, '0')}${extensaoReal(c.orig(k))}');
      }
      for (final f in fs) {
        await enc.addFile(f, '${(++n).toString().padLeft(4, '0')}.jpg');
      }
    }
    await enc.close();
    return destino;
  }

  /// .png/.webp/.jpg pelos primeiros bytes (orig/k.img não tem extensão).
  String extensaoReal(File f) {
    final b = f.openSync()..setPositionSync(0);
    final cab = b.readSync(4);
    b.closeSync();
    if (cab.length >= 2 && cab[0] == 0x89) return '.png';
    if (cab.length >= 4 && String.fromCharCodes(cab) == 'RIFF') return '.webp';
    return '.jpg';
  }
}
