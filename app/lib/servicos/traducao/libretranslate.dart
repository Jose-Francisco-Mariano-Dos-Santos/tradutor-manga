// LibreTranslate: servidor público ou próprio; "q" em lista = várias falas
// por pedido. Chave só se o servidor exigir.
import 'package:http/http.dart' as http;

import 'motor.dart';

const _codigos = {'zh': 'zh-Hans', 'zh-tw': 'zh-Hant'};

class MotorLibre extends MotorTraducao {
  final String de, para, chave, servidor;
  final http.Client _c;
  MotorLibre(this.de, this.para, String chave, {String servidor = '', http.Client? cliente})
      : chave = chave.trim(),
        servidor = (servidor.trim().isEmpty ? motoresOnline['libre']!.extraPadrao! : servidor.trim())
            .replaceAll(RegExp(r'/+$'), ''),
        _c = cliente ?? http.Client();

  @override
  String get id => 'libre';
  @override
  bool get precisaInternet => true;

  @override
  Future<String> traduzir(String texto) async => (await traduzirLote([texto])).first;

  @override
  Future<List<String>> traduzirLote(List<String> textos, {List<Par> contexto = const []}) async {
    final Uri url;
    try {
      url = Uri.parse('$servidor/translate');
      if (!url.hasScheme || url.host.isEmpty) throw const FormatException();
    } on FormatException {
      throw ErroTraducao('LibreTranslate: endereço do servidor inválido ($servidor)');
    }
    final r = <String>[];
    for (final b in blocos(textos, 50)) {
      final j = await pedirJson(_c, 'LibreTranslate', url, corpo: {
        'q': b,
        'source': _codigos[de] ?? de,
        'target': _codigos[para] ?? para,
        'format': 'text',
        if (chave.isNotEmpty) 'api_key': chave,
      });
      final t = campo('LibreTranslate', () {
        final x = (j as Map)['translatedText'];
        return x is List ? x.cast<String>() : [x as String];
      });
      if (t.length != b.length) throw const ErroTraducao('LibreTranslate: resposta incompleta');
      r.addAll(t);
    }
    return r;
  }

  @override
  Future<void> fechar() async => _c.close();
}
