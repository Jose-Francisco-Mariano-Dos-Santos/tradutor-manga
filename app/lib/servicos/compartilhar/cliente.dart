// Lado de quem recebe o link: lê a lista do outro aparelho, compara com a
// biblioteca e baixa só o que é novo ou mais recente.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../dados/biblioteca.dart';
import '../../dados/pacote.dart';

class ErroCompartilhar implements Exception {
  final String mensagem;
  const ErroCompartilhar(this.mensagem);
  @override
  String toString() => mensagem;
}

class CapituloRemoto {
  final String id, nome;
  final double modificado;
  final int paginas;
  final List<String> pasta;
  CapituloRemoto(this.id, this.nome, this.modificado, this.paginas, this.pasta);
  static CapituloRemoto fromJson(Map j) => CapituloRemoto(j['id'] as String, j['nome'] as String? ?? '?',
      (j['modificado'] as num).toDouble(), j['paginas'] as int? ?? 0, [...(j['pasta'] as List? ?? const []).cast<String>()]);
}

class ListaRemota {
  final String titulo;
  final List<CapituloRemoto> capitulos;
  final Map<String, double> apagados; // id -> quando foi para a lixeira de lá
  ListaRemota(this.titulo, this.capitulos, this.apagados);
}

/// O que a sincronia vai fazer.
class PlanoSincronia {
  final novos = <CapituloRemoto>[], atualizar = <CapituloRemoto>[], iguais = <CapituloRemoto>[];

  /// Capítulos daqui que foram para a lixeira de lá depois da última mudança daqui.
  final paraLixeira = <String>[];
  bool get vazio => novos.isEmpty && atualizar.isEmpty && paraLixeira.isEmpty;
  List<CapituloRemoto> get baixar => [...novos, ...atualizar];
}

PlanoSincronia planejar(Biblioteca bib, ListaRemota l) {
  final p = PlanoSincronia();
  for (final c in l.capitulos) {
    final local = bib.porId(c.id);
    if (local == null) {
      p.novos.add(c);
    } else if (local.modificado < c.modificado) {
      p.atualizar.add(c);
    } else {
      p.iguais.add(c);
    }
  }
  for (final e in l.apagados.entries) {
    final local = bib.porId(e.key);
    if (local != null && !bib.indice.naLixeira(local.nome) && local.modificado <= e.value) p.paraLixeira.add(local.nome);
  }
  return p;
}

/// Link colado (com ou sem texto em volta, barra no fim) → `http://ip:porta/c/<token>`.
Uri? normalizarLink(String texto) {
  final m = RegExp(r'https?://[^\s<>"]+').firstMatch(texto);
  if (m == null) return null;
  final u = Uri.tryParse(m[0]!);
  if (u == null || u.host.isEmpty) return null;
  final s = u.pathSegments.where((x) => x.isNotEmpty).toList();
  if (s.length < 2 || s[0] != 'c') return null;
  return u.replace(pathSegments: ['c', s[1]], query: null, fragment: null);
}

class ClienteCompartilhar {
  final http.Client _http;
  ClienteCompartilhar([http.Client? cliente]) : _http = cliente ?? http.Client();

  static const _semConexao = 'Não consegui conectar. Os dois aparelhos estão na mesma Wi-Fi e a tela do '
      'link continua aberta no outro?';

  Future<ListaRemota> lista(Uri link) async {
    final http.Response r;
    try {
      r = await _http.get(link.replace(pathSegments: [...link.pathSegments, 'lista.json'])).timeout(const Duration(seconds: 15));
    } on SocketException {
      throw const ErroCompartilhar(_semConexao);
    } on TimeoutException {
      throw const ErroCompartilhar(_semConexao);
    } on http.ClientException {
      throw const ErroCompartilhar(_semConexao);
    }
    if (r.statusCode == 404) throw const ErroCompartilhar('Link inválido ou expirado: peça um novo.');
    if (r.statusCode != 200) throw ErroCompartilhar('O outro aparelho respondeu com erro ${r.statusCode}.');
    try {
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
      if ((j['formato'] as num? ?? 0) > versaoPacote) {
        throw const ErroCompartilhar('O outro aparelho tem uma versão mais nova do app: atualize este.');
      }
      return ListaRemota(
        j['titulo'] as String? ?? '',
        [for (final c in j['capitulos'] as List) CapituloRemoto.fromJson(c as Map)],
        {for (final a in j['apagados'] as List? ?? const []) (a as Map)['id'] as String: (a['em'] as num).toDouble()},
      );
    } on ErroCompartilhar {
      rethrow;
    } catch (_) {
      throw const ErroCompartilhar('Isso não parece um link do Tradutor de Mangá.');
    }
  }

  /// Baixa o pacote [id] para [destino]. [progresso]: bytes recebidos e total.
  Future<void> baixar(Uri link, String id, File destino,
      {void Function(int recebidos, int? total)? progresso, bool Function()? cancelado}) async {
    final http.StreamedResponse r;
    try {
      r = await _http
          .send(http.Request('GET', link.replace(pathSegments: [...link.pathSegments, 'cap', id])))
          .timeout(const Duration(seconds: 30));
    } on SocketException {
      throw const ErroCompartilhar(_semConexao);
    } on TimeoutException {
      throw const ErroCompartilhar(_semConexao);
    } on http.ClientException {
      throw const ErroCompartilhar(_semConexao);
    }
    if (r.statusCode != 200) throw ErroCompartilhar('Capítulo indisponível (erro ${r.statusCode}).');
    final saida = destino.openWrite();
    var n = 0;
    try {
      await for (final b in r.stream) {
        if (cancelado?.call() ?? false) throw const ErroCompartilhar('Cancelado.');
        saida.add(b);
        n += b.length;
        progresso?.call(n, r.contentLength);
      }
    } on ErroCompartilhar {
      rethrow;
    } catch (_) {
      throw const ErroCompartilhar('A conexão caiu no meio do download.');
    } finally {
      await saida.close();
    }
    if (r.contentLength != null && n != r.contentLength) throw const ErroCompartilhar('A conexão caiu no meio do download.');
  }

  void fechar() => _http.close();
}
