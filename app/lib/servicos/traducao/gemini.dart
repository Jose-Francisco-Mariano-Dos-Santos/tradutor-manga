// Gemini (Google AI Studio): generateContent com resposta em JSON.
import 'package:http/http.dart' as http;

import 'llm.dart';
import 'motor.dart';

class MotorGemini extends MotorLlm {
  final String chave, modelo;
  final http.Client _c;
  MotorGemini(super.de, super.para, this.chave, {String modelo = '', http.Client? cliente})
      : modelo = modelo.trim().isEmpty ? motoresOnline['gemini']!.extraPadrao! : modelo.trim(),
        _c = cliente ?? http.Client();

  @override
  String get id => 'gemini';

  Uri get url => Uri.https('generativelanguage.googleapis.com', '/v1beta/models/$modelo:generateContent');

  @override
  Future<String> conversar(String sistema, String usuario) async {
    final r = await pedirJson(_c, 'Gemini', url, cabecalhos: {
      'x-goog-api-key': chave.trim()
    }, corpo: {
      'systemInstruction': {
        'parts': [
          {'text': sistema}
        ]
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': usuario}
          ]
        }
      ],
      'generationConfig': {'responseMimeType': 'application/json', 'temperature': 0.3},
    });
    return campo('Gemini', () {
      final partes = (((r as Map)['candidates'] as List).first as Map)['content']['parts'] as List;
      return [
        for (final p in partes.cast<Map>())
          if (p['thought'] != true) p['text'] as String
      ].join();
    });
  }

  @override
  Future<void> fechar() async => _c.close();
}
