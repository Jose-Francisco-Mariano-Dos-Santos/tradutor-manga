// Interface dos tradutores (ML Kit no aparelho e os online) + pedido HTTP
// com erros legíveis. Os online recebem a página inteira num pedido
// ([MotorTraducao.traduzirLote]) para a tradução ter contexto.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class ErroTraducao implements Exception {
  final String mensagem;

  /// Código HTTP, quando veio de um servidor (401/403/456 = não adianta repetir).
  final int? status;
  const ErroTraducao(this.mensagem, {this.status});
  @override
  String toString() => mensagem;
}

/// Fala já traduzida antes no capítulo (mantém nomes e tom entre páginas).
typedef Par = (String original, String traducao);

abstract class MotorTraducao {
  String get id => 'mlkit';
  bool get precisaInternet => false;

  Future<String> traduzir(String texto);

  /// Mesma ordem e tamanho de [textos]; "" = não traduziu aquela fala.
  /// Os online lançam [ErroTraducao] se o pedido inteiro falhar (o
  /// [Tradutor] passa para o próximo motor).
  Future<List<String>> traduzirLote(List<String> textos, {List<Par> contexto = const []}) =>
      Future.wait(textos.map((t) async {
        try {
          return await traduzir(t);
        } catch (_) {
          return ''; // uma fala ruim não derruba as outras
        }
      }));

  Future<void> fechar() async {}
}

/// Ficha de cada motor para as telas.
class InfoMotor {
  final String id, nome, descricao, site;
  final bool chaveObrigatoria;
  final String? rotuloExtra, extraPadrao;
  const InfoMotor(this.id, this.nome, this.descricao,
      {this.site = '', this.chaveObrigatoria = true, this.rotuloExtra, this.extraPadrao});
}

const infoMlKit = InfoMotor('mlkit', 'No aparelho (ML Kit)', 'Offline, sempre disponível; tradução mais simples.',
    chaveObrigatoria: false);

/// Online, na ordem sugerida.
const motoresOnline = <String, InfoMotor>{
  'groq': InfoMotor('groq', 'Groq (IA)', 'A melhor em contexto: a página inteira de uma vez. Grátis com limite diário.',
      site: 'console.groq.com/keys', rotuloExtra: 'Modelo', extraPadrao: 'openai/gpt-oss-120b'),
  'deepl': InfoMotor('deepl', 'DeepL', 'Boa qualidade. Grátis: 500 mil caracteres por mês.',
      site: 'deepl.com/pro-api'),
  'microsoft': InfoMotor('microsoft', 'Microsoft Translator',
      'Boa qualidade, fala por fala. Grátis (Azure F0): 2 milhões de caracteres por mês.',
      site: 'portal.azure.com', rotuloExtra: 'Região do recurso (ex.: brazilsouth)', extraPadrao: ''),
  'gemini': InfoMotor('gemini', 'Gemini (IA)', 'Ótima em contexto. Cota grátis varia por conta.',
      site: 'aistudio.google.com/apikey', rotuloExtra: 'Modelo', extraPadrao: 'gemini-flash-latest'),
  'libre': InfoMotor('libre', 'LibreTranslate', 'Software livre; servidor público ou próprio. Chave opcional.',
      site: 'libretranslate.com', chaveObrigatoria: false, rotuloExtra: 'Endereço do servidor',
      extraPadrao: 'https://libretranslate.com'),
};

String nomeMotor(String id) => id == 'mlkit' ? infoMlKit.nome : motoresOnline[id]?.nome ?? id;

String mensagemHttp(int status, String corpo) {
  final base = switch (status) {
    401 || 403 => 'chave inválida ou sem permissão',
    404 => 'endereço ou modelo não encontrado',
    413 => 'texto grande demais',
    429 => 'limite de pedidos atingido (cota grátis); tente mais tarde',
    456 => 'cota do mês esgotada',
    >= 500 => 'servidor fora do ar (erro $status)',
    _ => 'pedido recusado (erro $status)',
  };
  final d = _detalhe(corpo);
  return d.isEmpty || status == 429 || status == 456 ? base : '$base: $d';
}

/// Mensagem curta do servidor (campo "message"/"error"), se houver.
String _detalhe(String corpo) {
  try {
    final j = jsonDecode(corpo);
    Object? m = j is Map ? (j['error'] ?? j['message']) : null;
    if (m is Map) m = m['message'];
    if (m is List && m.isNotEmpty) m = m.first;
    if (m is Map) m = m['message'];
    final s = (m ?? '').toString().trim();
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  } catch (_) {
    return '';
  }
}

/// POST (ou GET) com JSON; erros de rede/servidor viram [ErroTraducao]
/// com o nome do motor na frente ("Groq: sem internet").
Future<Object?> pedirJson(http.Client cliente, String nome, Uri url,
    {Map<String, String> cabecalhos = const {}, Object? corpo, Duration limite = const Duration(seconds: 60)}) async {
  final h = {'Content-Type': 'application/json; charset=utf-8', ...cabecalhos};
  final http.Response r;
  try {
    r = await (corpo == null ? cliente.get(url, headers: h) : cliente.post(url, headers: h, body: jsonEncode(corpo)))
        .timeout(limite);
  } on TimeoutException {
    throw ErroTraducao('$nome: o servidor demorou demais para responder');
  } on SocketException {
    throw ErroTraducao('$nome: sem internet');
  } on http.ClientException {
    throw ErroTraducao('$nome: sem internet');
  }
  final texto = utf8.decode(r.bodyBytes, allowMalformed: true);
  if (r.statusCode != 200) throw ErroTraducao('$nome: ${mensagemHttp(r.statusCode, texto)}', status: r.statusCode);
  try {
    return jsonDecode(texto);
  } catch (_) {
    throw ErroTraducao('$nome: resposta inválida do servidor');
  }
}

/// Lê um campo da resposta; formato inesperado vira [ErroTraducao].
T campo<T>(String nome, T Function() ler) {
  try {
    return ler();
  } catch (_) {
    throw ErroTraducao('$nome: resposta em formato inesperado');
  }
}

/// Divide em pedidos de até [n] itens.
Iterable<List<T>> blocos<T>(List<T> l, int n) sync* {
  for (var i = 0; i < l.length; i += n) {
    yield l.sublist(i, i + n > l.length ? l.length : i + n);
  }
}
