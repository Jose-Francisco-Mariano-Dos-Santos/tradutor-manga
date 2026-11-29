// Groq: API no formato da OpenAI (chat/completions), modo JSON.
import 'package:http/http.dart' as http;

import 'llm.dart';
import 'motor.dart';

class MotorGroq extends MotorLlm {
  final String chave, modelo;
  final http.Client _c;
  MotorGroq(super.de, super.para, this.chave, {String modelo = '', http.Client? cliente})
      : modelo = modelo.trim().isEmpty ? motoresOnline['groq']!.extraPadrao! : modelo.trim(),
        _c = cliente ?? http.Client();

  static final url = Uri.parse('https://api.groq.com/openai/v1/chat/completions');

  @override
  String get id => 'groq';

  @override
  Future<String> conversar(String sistema, String usuario) async {
    final r = await pedirJson(_c, 'Groq', url, cabecalhos: {
      'Authorization': 'Bearer ${chave.trim()}'
    }, corpo: {
      'model': modelo,
      'temperature': 0.3,
      'response_format': {'type': 'json_object'},
      if (modelo.startsWith('openai/gpt-oss')) 'reasoning_effort': 'low',
      'messages': [
        {'role': 'system', 'content': sistema},
        {'role': 'user', 'content': usuario},
      ],
    });
    return campo('Groq', () => (((r as Map)['choices'] as List).first as Map)['message']['content'] as String);
  }

  @override
  Future<void> fechar() async => _c.close();
}
