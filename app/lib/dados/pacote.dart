// Pacote do app: um .cbz que qualquer leitor abre (páginas traduzidas na
// raiz) e que o app do outro lado restaura inteiro, sem traduzir de novo:
//
//   0001.jpg 0002.jpg …     páginas traduzidas (tiles), na ordem
//   tradutor.json           id, nome, datas, config, pasta, favorito e, por
//                           página, estado, dimensões, tiles e original
//   tradutor/orig/<k>.img   originais (extensão que os leitores ignoram)
//   tradutor/ocr/<k>.json   texto já lido (refazer sem ler de novo)
//
// Pasta = .zip com um pacote por capítulo. Mesmo id já na biblioteca: o mais
// recente (modificado) vence; o local mantém nome, pasta e favorito.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';

import '../nucleo/motor.dart';
import 'biblioteca.dart';

const versaoPacote = 1;
const arquivoMeta = 'tradutor.json';

final _idValido = RegExp(r'^[0-9a-f]{8,32}$');
final _chaveValida = RegExp(r'^\d{1,6}$');

/// O que uma importação de pacote fez (nomes dos capítulos daqui).
class ResultadoImportacao {
  final novos = <String>[], atualizados = <String>[], iguais = <String>[], ignorados = <String>[];
  int get recebidos => novos.length + atualizados.length;
  void somar(ResultadoImportacao o) {
    novos.addAll(o.novos);
    atualizados.addAll(o.atualizados);
    iguais.addAll(o.iguais);
    ignorados.addAll(o.ignorados);
  }

  String resumo() => [
        if (novos.isNotEmpty) '${novos.length} novo${novos.length == 1 ? '' : 's'}',
        if (atualizados.isNotEmpty) '${atualizados.length} atualizado${atualizados.length == 1 ? '' : 's'}',
        if (iguais.isNotEmpty) '${iguais.length} já em dia',
        if (ignorados.isNotEmpty) 'não importado: ${ignorados.join('; ')}',
      ].join(' · ');
}

/// Pasta do capítulo como [(nome, cor)] da raiz até ela.
List<(String, int)> caminhoDe(Biblioteca bib, String cap) =>
    [for (final p in bib.indice.caminho(bib.indice.pastaDe(cap))) (p.nome, p.cor)];

Future<File> exportarPacote(Biblioteca bib, Capitulo c, Directory tmp) async {
  final destino = File('${tmp.path}/${c.nome}.cbz');
  final enc = ZipFileEncoder()..create(destino.path, level: 0); // JPEG já é comprimido
  var n = 0;
  String prox(String ext) => '${(++n).toString().padLeft(4, '0')}$ext';
  final paginas = <String, Object?>{};
  try {
    for (final k in c.chaves) {
      final fs = c.arquivosTraduzidos(k).where((f) => f.existsSync()).toList();
      final tiles = <String>[];
      for (final f in fs) {
        final nome = prox('.jpg');
        await enc.addFile(f, nome);
        tiles.add(nome);
      }
      String orig;
      if (fs.isEmpty) {
        // sem tradução: o original é a página que os leitores mostram
        orig = prox(bib.extensaoReal(c.orig(k)));
        await enc.addFile(c.orig(k), orig);
      } else {
        orig = 'tradutor/orig/$k.img';
        await enc.addFile(c.orig(k), orig);
      }
      final ocr = File('${c.dir.path}/ocr/$k.json');
      if (ocr.existsSync()) await enc.addFile(ocr, 'tradutor/ocr/$k.json');
      paginas[k] = {
        'estado': c.paginas[k],
        'dims': c.dims[k],
        'tiles': tiles,
        'orig': orig,
        if (c.arquivos[k] != null) 'arquivo': c.arquivos[k]!.toJson(),
      };
    }
    enc.addArchiveFile(ArchiveFile.string(
        arquivoMeta,
        const JsonEncoder.withIndent(' ').convert({
          'formato': versaoPacote,
          'app': 'tradutor_manga',
          'id': c.id,
          'nome': c.nome,
          'modificado': c.modificado,
          'criado': c.criado,
          'origem': c.origem,
          'ordemPaginas': c.ordemPaginas,
          'alerta': c.alerta,
          'cfg': c.cfg.toJson(),
          'pasta': [for (final (nome, cor) in caminhoDe(bib, c.nome)) {'nome': nome, 'cor': cor}],
          'favorito': bib.indice.favorito(c.nome),
          'paginas': paginas,
        })));
  } finally {
    await enc.close();
  }
  return destino;
}

/// .zip com um pacote por capítulo, nas pastas de cada um ([nomes] = capítulos daqui).
Future<File> exportarZipPacotes(Biblioteca bib, Iterable<String> nomes, Directory tmp, String nomeZip) async {
  final destino = File('${tmp.path}/$nomeZip.zip');
  final trabalho = Directory('${tmp.path}/zip_${DateTime.now().microsecondsSinceEpoch}')..createSync(recursive: true);
  final enc = ZipFileEncoder()..create(destino.path, level: 0);
  try {
    for (final nome in nomes) {
      final c = bib.capitulo(nome);
      if (c == null) continue;
      final cbz = await exportarPacote(bib, c, trabalho);
      final pastas = [for (final (n, _) in caminhoDe(bib, nome)) n.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')];
      await enc.addFile(cbz, [...pastas, '${c.nome}.cbz'].join('/'));
      cbz.deleteSync();
    }
  } finally {
    await enc.close();
    trabalho.deleteSync(recursive: true);
  }
  return destino;
}

/// O arquivo é um pacote do app (ou um .zip com pacotes)? Só lê o índice do zip.
Future<bool> ehPacote(String caminho) async {
  final ext = extensaoArquivo(caminho);
  if (ext != '.cbz' && ext != '.zip') return false;
  InputFileStream? f;
  try {
    f = InputFileStream(caminho);
    final arq = ZipDecoder().decodeStream(f);
    return arq.find(arquivoMeta) != null || arq.files.any((e) => e.isFile && e.name.toLowerCase().endsWith('.cbz'));
  } catch (_) {
    return false;
  } finally {
    await f?.close();
  }
}

/// Importa um pacote (.cbz) ou um .zip de pacotes. [podeSubstituir]: falso
/// para um capítulo que não pode ser trocado agora (traduzindo).
Future<ResultadoImportacao> importarPacote(Biblioteca bib, String caminho,
    {bool Function(Capitulo)? podeSubstituir}) async {
  final r = ResultadoImportacao();
  final nomeArq = caminho.split(Platform.pathSeparator).last;
  final f = InputFileStream(caminho);
  try {
    final Archive arq;
    try {
      arq = ZipDecoder().decodeStream(f);
    } catch (_) {
      r.ignorados.add('$nomeArq: arquivo ilegível ou corrompido');
      return r;
    }
    if (arq.find(arquivoMeta) != null) {
      _importarUm(bib, arq, nomeArq, r, podeSubstituir);
      return r;
    }
    for (final e in arq.files) {
      if (!e.isFile || !e.name.toLowerCase().endsWith('.cbz')) continue;
      final tmp = File('${bib.raiz.path}/.recebendo_${DateTime.now().microsecondsSinceEpoch}.cbz');
      final nome = e.name.split('/').last;
      try {
        final saida = OutputFileStream(tmp.path);
        e.writeContent(saida);
        await saida.close();
        final dentro = InputFileStream(tmp.path);
        try {
          final a = ZipDecoder().decodeStream(dentro);
          if (a.find(arquivoMeta) == null) {
            r.ignorados.add('$nome: não é um pacote do app (importe pelo Novo capítulo)');
          } else {
            _importarUm(bib, a, nome, r, podeSubstituir);
          }
        } finally {
          await dentro.close();
        }
      } catch (_) {
        r.ignorados.add('$nome: arquivo ilegível ou corrompido');
      } finally {
        if (tmp.existsSync()) tmp.deleteSync();
      }
    }
    if (r.recebidos + r.iguais.length + r.ignorados.length == 0) r.ignorados.add('$nomeArq: nenhum pacote dentro');
    return r;
  } finally {
    await f.close();
  }
}

void _importarUm(Biblioteca bib, Archive arq, String nomeArq, ResultadoImportacao r,
    bool Function(Capitulo)? podeSubstituir) {
  final Map meta;
  try {
    meta = jsonDecode(utf8.decode(arq.find(arquivoMeta)!.content)) as Map;
  } catch (_) {
    r.ignorados.add('$nomeArq: tradutor.json ilegível');
    return;
  }
  if ((meta['formato'] as num? ?? 0) > versaoPacote) {
    r.ignorados.add('$nomeArq: feito por uma versão mais nova do app (atualize este)');
    return;
  }
  final id = meta['id'], mod = meta['modificado'];
  if (id is! String || !_idValido.hasMatch(id) || mod is! num) {
    r.ignorados.add('$nomeArq: tradutor.json incompleto');
    return;
  }
  final nome = meta['nome'] is String ? meta['nome'] as String : nomeArq;
  final existente = bib.porId(id);
  if (existente != null && existente.modificado >= mod) {
    r.iguais.add(existente.nome);
    return;
  }
  if (existente != null && podeSubstituir != null && !podeSubstituir(existente)) {
    r.ignorados.add('${existente.nome}: traduzindo agora neste aparelho (tente depois)');
    return;
  }
  final dir = Directory('${bib.raiz.path}/.recebendo_${DateTime.now().microsecondsSinceEpoch}')..createSync();
  try {
    Directory('${dir.path}/orig').createSync();
    Directory('${dir.path}/ocr').createSync();
    final c = Capitulo(dir);
    c.cfg = Config.fromJson(meta['cfg'] as Map);
    for (final e in (meta['paginas'] as Map).entries) {
      final k = e.key as String, pm = e.value as Map;
      if (!_chaveValida.hasMatch(k)) throw const FormatException('página com nome inválido');
      final orig = arq.find(pm['orig'] as String);
      if (orig == null) throw const FormatException('falta o original');
      c.orig(k).writeAsBytesSync(orig.content);
      final tiles = (pm['tiles'] as List).cast<String>();
      for (final (i, t) in tiles.indexed) {
        final a = arq.find(t);
        if (a == null) throw const FormatException('falta uma página traduzida');
        File('${dir.path}/${k}_$i.jpg').writeAsBytesSync(a.content);
      }
      final ocr = arq.find('tradutor/ocr/$k.json');
      if (ocr != null) File('${dir.path}/ocr/$k.json').writeAsBytesSync(ocr.content);
      final estado = pm['estado'] as String? ?? 'pendente';
      // sem tiles a página não tem o que mostrar: traduz deste lado
      c.paginas[k] = tiles.isEmpty && estado != 'pendente' ? 'pendente' : estado;
      if (pm['dims'] is List) c.dims[k] = (pm['dims'] as List).cast<int>();
      c.tiles[k] = tiles.length;
      c.versao[k] = (existente?.versao[k] ?? 0) + 1; // o leitor não mostra a imagem velha
      if (pm['arquivo'] is List) c.arquivos[k] = InfoArquivo.fromJson(pm['arquivo'] as List);
    }
    if (c.paginas.isEmpty) throw const FormatException('sem páginas');
    c.id = id;
    c.modificado = mod.toDouble();
    c.criado = (meta['criado'] as num? ?? mod).toDouble();
    c.origem = meta['origem'] as String? ?? '';
    c.ordemPaginas = meta['ordemPaginas'] as String? ?? '';
    c.alerta = meta['alerta'] as String? ?? '';
    c.status = c.paginas.values.contains('pendente') ? 'fila' : 'pronto';
    c.salvar(tocar: false);
    if (existente != null) {
      bib.instalar(dir, existente.nome);
      r.atualizados.add(existente.nome);
    } else {
      final local = bib.nomeLivre(nome);
      bib.instalar(dir, local);
      final caminho = [
        for (final p in meta['pasta'] as List? ?? const [])
          if (p is Map && p['nome'] is String) (p['nome'] as String, p['cor'] as int? ?? 0xFF607D8B)
      ];
      bib.indice.info(local)
        ..pastaId = bib.indice.garantirCaminho(caminho)
        ..favorito = meta['favorito'] == true;
      bib.indice.salvar();
      r.novos.add(local);
    }
  } catch (_) {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    r.ignorados.add('$nome: pacote corrompido');
  }
}
