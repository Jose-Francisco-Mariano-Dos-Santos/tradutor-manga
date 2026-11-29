// DeepL API: várias falas por pedido; as falas anteriores vão no campo
// "context" (ajuda a tradução e não é cobrado). Chave terminada em ":fx" =
// plano grátis (api-free.deepl.com).
import 'package:http/http.dart' as http;

import 'motor.dart';

const _origem = {'ko': 'KO', 'ja': 'JA', 'zh': 'ZH', 'zh-tw': 'ZH', 'en': 'EN', 'pt': 'PT', 'es': 'ES'};
const _destino = {'pt': 'PT-BR', 'en': 'EN-US', 'es': 'ES'};

class MotorDeepl extends MotorTraducao {
  final String de, para, chave;
  final http.Client _c;
  MotorDeepl(this.de, this.para, String chave, {http.Client? cliente})
      : chave = chave.trim(),
        _c = cliente ?? http.Client();

  @override
  String get id => 'deepl';
  @override
  bool get precisaInternet => true;

  String get host => chave.endsWith(':fx') ? 'api-free.deepl.com' : 'api.deepl.com';
  Map<String, String> get _cab => {'Authorization': 'DeepL-Auth-Key $chave'};

  @override
  Future<String> traduzir(String texto) async => (await traduzirLote([texto])).first;

  @override
  Future<List<String>> traduzirLote(List<String> textos, {List<Par> contexto = const []}) async {
    final r = <String>[];
    final ctx = [for (final (o, _) in contexto) o].join('\n');
    for (final b in blocos(textos, 50)) {
      final j = await pedirJson(_c, 'DeepL', Uri.https(host, '/v2/translate'), cabecalhos: _cab, corpo: {
        'text': b,
        'source_lang': _origem[de] ?? de.toUpperCase(),
        'target_lang': _destino[para] ?? para.toUpperCase(),
        if (ctx.isNotEmpty) 'context': ctx,
      });
      final t = campo('DeepL', () => [for (final x in ((j as Map)['translations'] as List).cast<Map>()) x['text'] as String]);
      if (t.length != b.length) throw const ErroTraducao('DeepL: resposta incompleta');
      r.addAll(t);
    }
    return r;
  }

  /// (usados, limite) de caracteres no mês.
  Future<(int, int)> uso() async {
    final j = await pedirJson(_c, 'DeepL', Uri.https(host, '/v2/usage'), cabecalhos: _cab);
    return campo('DeepL', () => ((j as Map)['character_count'] as int, j['character_limit'] as int));
  }

  @override
  Future<void> fechar() async => _c.close();
}
