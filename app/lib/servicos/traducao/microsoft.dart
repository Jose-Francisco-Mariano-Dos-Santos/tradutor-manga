// Microsoft Translator (Azure, v3): várias falas por pedido, sem contexto
// entre elas. Recurso regional precisa da região no cabeçalho.
import 'package:http/http.dart' as http;

import 'motor.dart';

const _codigos = {'zh': 'zh-Hans', 'zh-tw': 'zh-Hant'};

class MotorMicrosoft extends MotorTraducao {
  final String de, para, chave, regiao;
  final http.Client _c;
  MotorMicrosoft(this.de, this.para, String chave, {String regiao = '', http.Client? cliente})
      : chave = chave.trim(),
        regiao = regiao.trim(),
        _c = cliente ?? http.Client();

  @override
  String get id => 'microsoft';
  @override
  bool get precisaInternet => true;

  Uri get url => Uri.https('api.cognitive.microsofttranslator.com', '/translate',
      {'api-version': '3.0', 'from': _codigos[de] ?? de, 'to': _codigos[para] ?? para});

  @override
  Future<String> traduzir(String texto) async => (await traduzirLote([texto])).first;

  @override
  Future<List<String>> traduzirLote(List<String> textos, {List<Par> contexto = const []}) async {
    final r = <String>[];
    for (final b in blocos(textos, 100)) {
      final j = await pedirJson(_c, 'Microsoft', url, cabecalhos: {
        'Ocp-Apim-Subscription-Key': chave,
        if (regiao.isNotEmpty) 'Ocp-Apim-Subscription-Region': regiao,
      }, corpo: [
        for (final t in b) {'Text': t}
      ]);
      final t = campo('Microsoft', () => [
            for (final x in (j as List).cast<Map>()) ((x['translations'] as List).first as Map)['text'] as String
          ]);
      if (t.length != b.length) throw const ErroTraducao('Microsoft: resposta incompleta');
      r.addAll(t);
    }
    return r;
  }

  @override
  Future<void> fechar() async => _c.close();
}
