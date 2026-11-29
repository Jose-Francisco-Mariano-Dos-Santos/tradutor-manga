// Tradução por modelo de linguagem (Groq, Gemini): a página inteira vai num
// pedido, numerada na ordem de leitura, com as falas anteriores do capítulo
// como contexto. A resposta é JSON {"1": "...", ...}; id que faltar é
// refeito sozinho.
import 'dart:convert';

import 'motor.dart';

const nomesLingua = {
  'ko': 'coreano', 'ja': 'japonês', 'zh': 'chinês simplificado', 'zh-tw': 'chinês tradicional',
  'en': 'inglês', 'pt': 'português do Brasil', 'es': 'espanhol',
};

String promptSistema(String de, String para) =>
    'Você é um tradutor profissional de mangá, manhwa e manhua. Traduza as falas de '
    '${nomesLingua[de] ?? de} para ${nomesLingua[para] ?? para}.\n'
    'Regras:\n'
    '- Linguagem natural de diálogo de quadrinho, curta (precisa caber no balão).\n'
    '- As falas vêm na ordem de leitura da página e podem continuar umas nas outras: use o contexto.\n'
    '- Mantenha os nomes próprios como nas traduções anteriores.\n'
    '- O texto vem de OCR e pode ter erros: corrija pelo sentido.\n'
    '- Onomatopeias viram a equivalente no idioma de destino.\n'
    '- Responda SOMENTE com um objeto JSON {"1": "tradução", "2": "..."} com exatamente as mesmas chaves recebidas.';

String mensagemUsuario(Map<String, String> falas, List<Par> contexto) {
  final b = StringBuffer();
  if (contexto.isNotEmpty) {
    b.writeln('Falas anteriores deste capítulo (já traduzidas; só para contexto):');
    for (final (o, t) in contexto) {
      b.writeln('- ${jsonEncode(o)} → ${jsonEncode(t)}');
    }
    b.writeln();
  }
  b.writeln('Falas desta página:');
  b.write(jsonEncode(falas));
  return b.toString();
}

/// Objeto JSON da resposta (aceita texto em volta e cercas ```json).
Map<String, String> lerRespostaJson(String s) {
  final i = s.indexOf('{'), j = s.lastIndexOf('}');
  if (i < 0 || j < i) throw const FormatException('resposta sem JSON');
  final m = jsonDecode(s.substring(i, j + 1));
  if (m is! Map) throw const FormatException('resposta não é um objeto');
  return {for (final e in m.entries) '${e.key}': e.value is String ? e.value as String : '${e.value ?? ''}'};
}

abstract class MotorLlm extends MotorTraducao {
  final String de, para;
  MotorLlm(this.de, this.para);

  /// Falas por pedido (páginas longas de manhwa viram vários pedidos).
  static const porPedido = 40;

  /// Manda o prompt e devolve o texto da resposta.
  Future<String> conversar(String sistema, String usuario);

  @override
  bool get precisaInternet => true;

  @override
  Future<String> traduzir(String texto) async => (await traduzirLote([texto])).first;

  @override
  Future<List<String>> traduzirLote(List<String> textos, {List<Par> contexto = const []}) async {
    final r = <String>[];
    for (final b in blocos(textos, porPedido)) {
      r.addAll(await _pedido(b, contexto));
    }
    if (textos.length > 1) {
      for (var i = 0; i < textos.length; i++) {
        if (r[i].isNotEmpty) continue;
        try {
          r[i] = (await _pedido([textos[i]], contexto)).first;
        } on ErroTraducao {
          break; // cota/rede: o Tradutor manda o resto para o próximo motor
        }
      }
    }
    return r;
  }

  Future<List<String>> _pedido(List<String> textos, List<Par> contexto) async {
    final resposta = await conversar(
        promptSistema(de, para), mensagemUsuario({for (var i = 0; i < textos.length; i++) '${i + 1}': textos[i]}, contexto));
    var m = const <String, String>{};
    try {
      m = lerRespostaJson(resposta);
    } on FormatException {
      // tudo faltando: refeito fala por fala
    }
    return [for (var i = 0; i < textos.length; i++) (m['${i + 1}'] ?? '').trim()];
  }
}
