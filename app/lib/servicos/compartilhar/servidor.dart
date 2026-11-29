// Link na mesma Wi-Fi: o app vira um servidor HTTP temporário.
//
//   GET /c/<token>             navegador: página com os arquivos; curl: o arquivo
//                              (.cbz de 1 capítulo, .zip do resto) — `curl -OJ <link>`
//   GET /c/<token>/lista.json  capítulos {id, nome, modificado, pasta, favorito} + apagados
//   GET /c/<token>/cap/<id>    pacote .cbz do capítulo
//   GET /c/<token>/tudo.zip    todos os pacotes
//
// Token de 128 bits; para ao chamar [parar], após [ocioso] sem pedidos válidos
// ou após [maxErros] tokens errados. Só a mesma rede alcança.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../../dados/biblioteca.dart';
import '../../dados/pacote.dart';
import '../../dados/seguranca.dart';

/// O que é compartilhado: capítulos, pastas (com o que houver dentro) ou tudo.
class Escopo {
  final Set<String> capitulos, pastas;
  final bool tudo;
  const Escopo({this.capitulos = const {}, this.pastas = const {}, this.tudo = false});
}

String novoToken() {
  final r = math.Random.secure();
  return base64Url.encode([for (var i = 0; i < 16; i++) r.nextInt(256)]).replaceAll('=', '');
}

/// IPv4 privados deste aparelho (Wi-Fi, roteador do próprio celular).
Future<List<String>> enderecosLocais() async {
  bool privado(InternetAddress a) {
    final b = a.rawAddress;
    return b[0] == 10 || (b[0] == 172 && b[1] >= 16 && b[1] < 32) || (b[0] == 192 && b[1] == 168);
  }

  final r = <String>[];
  for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
    for (final a in i.addresses) {
      if (privado(a)) {
        // Wi-Fi primeiro (wlan), dados móveis por último
        i.name.startsWith('wlan') ? r.insert(0, a.address) : r.add(a.address);
      }
    }
  }
  return r;
}

class ServidorCompartilhar {
  final Biblioteca bib;
  final Directory tmp;
  final Escopo escopo;
  final String titulo;
  final Duration ocioso;
  final int maxErros;

  /// Algo mudou (alguém baixou, parou): a tela redesenha.
  void Function()? aoMudar;

  /// "nome — 192.168.0.5" de cada download, mais recente por último.
  final registro = <String>[];
  String? motivoParada;

  ServidorCompartilhar(this.bib, this.tmp, this.escopo,
      {required this.titulo, this.ocioso = const Duration(minutes: 30), this.maxErros = 30});

  HttpServer? _srv;
  final String token = novoToken();
  var _erros = 0;
  Timer? _relogio;
  final _cache = <String, (double, File)>{}; // id -> (modificado, pacote)
  Directory? _pasta;

  bool get ativo => _srv != null;
  int get porta => _srv!.port;
  String link(String ip) => 'http://$ip:$porta/c/$token';

  Future<void> iniciar({InternetAddress? endereco, int porta = 0}) async {
    _pasta = tmp.createTempSync('link_');
    _srv = await HttpServer.bind(endereco ?? InternetAddress.anyIPv4, porta);
    _srv!.listen(_atender, onError: (_) {});
    _tocar();
  }

  Future<void> parar([String motivo = 'parado']) async {
    final s = _srv;
    if (s == null) return;
    _srv = null;
    motivoParada = motivo;
    _relogio?.cancel();
    await s.close(force: true);
    try {
      _pasta?.deleteSync(recursive: true);
    } catch (_) {}
    aoMudar?.call();
  }

  void _tocar() {
    _relogio?.cancel();
    _relogio = Timer(ocioso, () => parar('ninguém usou o link por ${ocioso.inMinutes} min'));
  }

  /// Capítulos do escopo agora (fora da lixeira).
  List<Capitulo> capitulos() {
    final i = bib.indice;
    final nomes = {...escopo.capitulos, for (final p in escopo.pastas) if (i.pastas.containsKey(p)) ...i.capitulosEm(p)};
    return [for (final c in bib.ordenados(todas: true)) if (escopo.tudo || nomes.contains(c.nome)) c];
  }

  /// Do escopo e na lixeira daqui: vão para a lixeira do outro lado.
  List<Map<String, Object>> apagados() {
    final i = bib.indice;
    final ds = {for (final p in escopo.pastas) if (i.pastas.containsKey(p)) ...i.descendentes(p)};
    return [
      for (final n in i.lixeira)
        if (escopo.tudo || escopo.capitulos.contains(n) || ds.contains(i.pastaDe(n)))
          if (bib.capitulo(n) case final c?) {'id': c.id, 'em': i.caps[n]!.apagadoEm!}
    ];
  }

  Map<String, Object> lista() => {
        'formato': versaoPacote,
        'titulo': titulo,
        'capitulos': [
          for (final c in capitulos())
            {
              'id': c.id,
              'nome': c.nome,
              'modificado': c.modificado,
              'paginas': c.paginas.length,
              'pasta': [for (final (n, _) in caminhoDe(bib, c.nome)) n],
              'favorito': bib.indice.favorito(c.nome),
            }
        ],
        'apagados': apagados(),
      };

  Future<File> _pacote(Capitulo c) async {
    final em = _cache[c.id];
    if (em != null && em.$1 == c.modificado && em.$2.existsSync()) return em.$2;
    final d = _pasta!.createTempSync('c');
    final f = await exportarPacote(bib, c, d);
    _cache[c.id] = (c.modificado, f);
    return f;
  }

  Future<void> _atender(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Cache-Control', 'no-store');
    try {
      final partes = req.uri.pathSegments;
      if (req.method != 'GET' && req.method != 'HEAD' ||
          partes.length < 2 ||
          partes[0] != 'c' ||
          !iguais(utf8.encode(partes[1]), utf8.encode(token))) {
        res.statusCode = HttpStatus.notFound;
        res.write('link inválido ou expirado');
        await res.close();
        if (partes.length >= 2 && partes[0] == 'c' && ++_erros >= maxErros) {
          await parar('tentativas demais com um link errado');
        }
        return;
      }
      _tocar();
      final resto = partes.sublist(2);
      final caps = capitulos();
      if (resto.isEmpty) {
        final html = (req.headers.value(HttpHeaders.acceptHeader) ?? '').contains('text/html');
        if (html) return await _pagina(res, caps);
        if (caps.length == 1) return await _enviar(req, await _pacote(caps.single), '${caps.single.nome}.cbz');
        return await _tudo(req, caps);
      }
      if (resto.length == 1 && resto[0] == 'lista.json') {
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(lista()));
        return await res.close();
      }
      if (resto.length == 1 && resto[0] == 'tudo.zip') return await _tudo(req, caps);
      if (resto.length == 2 && resto[0] == 'cap') {
        final c = caps.where((c) => c.id == resto[1]).firstOrNull;
        if (c != null) return await _enviar(req, await _pacote(c), '${c.nome}.cbz');
      }
      res.statusCode = HttpStatus.notFound;
      res.write('não encontrado');
      await res.close();
    } catch (e) {
      try {
        res.statusCode = HttpStatus.internalServerError;
        res.write('erro: $e');
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> _tudo(HttpRequest req, List<Capitulo> caps) async {
    final d = _pasta!.createTempSync('z');
    final nome = titulo.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final f = await exportarZipPacotes(bib, [for (final c in caps) c.nome], d, nome.isEmpty ? 'mangas' : nome);
    try {
      await _enviar(req, f, f.uri.pathSegments.last);
    } finally {
      d.deleteSync(recursive: true);
    }
  }

  Future<void> _enviar(HttpRequest req, File f, String nome) async {
    final res = req.response;
    final ascii = nome.replaceAll(RegExp(r'[^A-Za-z0-9._ ()-]'), '_');
    res.headers
      ..contentType = ContentType('application', nome.endsWith('.zip') ? 'zip' : 'vnd.comicbook+zip')
      ..contentLength = f.lengthSync()
      ..set('Content-Disposition', 'attachment; filename="$ascii"; filename*=UTF-8\'\'${Uri.encodeComponent(nome)}');
    if (req.method == 'HEAD') return res.close();
    await res.addStream(f.openRead());
    await res.close();
    registro.add('$nome — ${req.connectionInfo?.remoteAddress.address ?? '?'}');
    if (registro.length > 50) registro.removeAt(0);
    aoMudar?.call();
  }

  Future<void> _pagina(HttpResponse res, List<Capitulo> caps) async {
    String esc(String s) => const HtmlEscape().convert(s);
    final base = '/c/$token';
    res.headers.contentType = ContentType.html;
    res.write('''<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(titulo)}</title>
<style>body{font-family:sans-serif;max-width:640px;margin:0 auto;padding:16px;background:#121212;color:#eee}
a{color:#ff6f86}li{margin:8px 0}small{color:#aaa}</style></head><body>
<h1>${esc(titulo)}</h1>
<p><a href="$base/tudo.zip">Baixar tudo (.zip)</a> · ${caps.length} capítulo${caps.length == 1 ? '' : 's'}</p><ul>''');
    for (final c in caps) {
      final pasta = [for (final (n, _) in caminhoDe(bib, c.nome)) n].join(' › ');
      res.write('<li><a href="$base/cap/${c.id}">${esc(c.nome)}.cbz</a> <small>${c.paginas.length} páginas'
          '${pasta.isEmpty ? '' : ' · ${esc(pasta)}'}</small></li>');
    }
    res.write('</ul><p><small>Abra os .cbz em qualquer leitor de quadrinhos ou importe no Tradutor de Mangá '
        '(pasta, favoritos e originais vêm junto).</small></p></body></html>');
    await res.close();
  }
}
