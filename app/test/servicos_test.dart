import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/texto.dart';
import 'package:tradutor_manga/servicos/ocr.dart';
import 'package:tradutor_manga/servicos/tradutor.dart';
import 'package:tradutor_manga/ui/config.dart';

import 'fakes.dart';

void main() {
  group('idiomas -> ML Kit (REGRESSÃO: idioma sem modelo)', () {
    test('toda origem e todo destino têm modelo de tradução e OCR', () {
      for (final c in [...idiomas.keys, ...destinos.keys]) {
        expect(() => linguaDo(c), returnsNormally, reason: c);
      }
      expect(linguaDo('ko'), TranslateLanguage.korean);
      expect(linguaDo('ja'), TranslateLanguage.japanese);
      expect(linguaDo('zh-tw'), TranslateLanguage.chinese);
      expect(linguaDo('pt'), TranslateLanguage.portuguese);
      expect(linguaDo('es'), TranslateLanguage.spanish);
      expect(scriptDo('ko'), TextRecognitionScript.korean);
      expect(scriptDo('ja'), TextRecognitionScript.japanese);
      expect(scriptDo('zh'), TextRecognitionScript.chinese);
      expect(scriptDo('en'), TextRecognitionScript.latin);
    });

    test('idioma desconhecido falha alto (não vira inglês calado)', () {
      expect(() => linguaDo('xx'), throwsArgumentError);
    });

    test('a tela de configurações lista todo modelo que o app pode precisar', () {
      final usados = {for (final c in [...idiomas.keys, ...destinos.keys]) linguaDo(c)};
      final listados = {for (final c in nomesIdiomas.keys) linguaDo(c)};
      expect(listados.containsAll(usados), isTrue);
    });

    test('só o inglês é embutido', () {
      expect(modeloEmbutido('en'), isTrue);
      for (final c in ['ko', 'ja', 'zh', 'pt', 'es']) {
        expect(modeloEmbutido(c), isFalse);
      }
    });
  });

  group('mensagemDeErro', () {
    test('plugin ausente vira frase entendível', () {
      final m = mensagemDeErro(pluginAusente);
      expect(m, contains('tradutor do aparelho'));
      expect(m, isNot(contains('MissingPlugin')));
    });
    test('falta de internet', () {
      expect(mensagemDeErro(PlatformException(code: 'x', message: 'Network error while downloading')),
          contains('sem internet'));
    });
  });

  group('CacheTraducao', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('cache_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('grava só o novo e recarrega', () {
      final f = File('${dir.path}/c.jsonl');
      final c = CacheTraducao(f)
        ..put('a', '1')
        ..put('b', 'linha\ncom quebra')
        ..gravar();
      expect(f.readAsLinesSync().length, 2);
      c
        ..put('c', '3')
        ..gravar();
      expect(f.readAsLinesSync().length, 3); // acrescentou, não reescreveu
      final d = CacheTraducao(f);
      expect(d.get('a'), '1');
      expect(d.get('b'), 'linha\ncom quebra');
      expect(d.get('c'), '3');
    });

    test('linha corrompida (app fechado no meio) é ignorada', () {
      final f = File('${dir.path}/c.jsonl')..writeAsStringSync('["a","1"]\n["b",\n["c","3"]\n');
      final c = CacheTraducao(f);
      expect(c.get('a'), '1');
      expect(c.get('c'), '3');
      expect(c.get('b'), isNull);
    });

    test('passa do limite: compacta mantendo as mais recentes', () {
      final f = File('${dir.path}/c.jsonl');
      final c = CacheTraducao(f, limite: 10);
      for (var i = 0; i < 30; i++) {
        c.put('k$i', 'v$i');
      }
      c.gravar();
      final d = CacheTraducao(f, limite: 10);
      expect(d.tamanho, 10);
      expect(d.get('k29'), 'v29');
      expect(d.get('k0'), isNull);
      expect(f.readAsLinesSync().length, 10);
    });

    test('limpar apaga o arquivo', () {
      final f = File('${dir.path}/c.jsonl');
      CacheTraducao(f)
        ..put('a', '1')
        ..gravar()
        ..limpar();
      expect(f.existsSync(), isFalse);
      expect(CacheTraducao(f).get('a'), isNull);
    });
  });

  group('Tradutor', () {
    late Directory dir;
    late CacheTraducao cache;
    late ModelosFalsos modelos;
    late MotorFalso motor;
    Tradutor novo([String de = 'ko', String para = 'pt']) =>
        Tradutor(de, para, cache, modelos: modelos, motor: (_, _) => motor);
    setUp(() {
      dir = Directory.systemTemp.createTempSync('trad_');
      cache = CacheTraducao(File('${dir.path}/c.jsonl'));
      modelos = ModelosFalsos();
      motor = MotorFalso();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('traduz e usa o cache na 2ª vez', () async {
      expect(await novo().traduzir(['안녕하세요']), {'안녕하세요': 'Olá'});
      expect(await novo().traduzir(['안녕하세요']), {'안녕하세요': 'Olá'});
      expect(motor.chamadas, 1);
    });

    test('REGRESSÃO: tradução antiga do cache (antes da correção) não volta', () async {
      cache.put('ko|pt|안녕하세요', 'tradução velha errada'); // chave da 1.1.0
      expect(await novo().traduzir(['안녕하세요']), {'안녕하세요': 'Olá'});
    });

    test('vai ao tradutor sem a pontuação de scanlation; o "~" volta', () async {
      final enviados = <String>[];
      final m = _MotorEco(enviados);
      final t = Tradutor('en', 'pt', cache, modelos: modelos, motor: (_, _) => m);
      final r = await t.traduzir(['Where am I?..', 'Not bad at all~']);
      expect(enviados, containsAll(['Where am I?', 'Not bad at all']));
      expect(r['Not bad at all~'], endsWith('~'));
    });

    test('baixa os modelos que faltam (origem e destino), uma vez', () async {
      await novo().traduzir(['안녕하세요']);
      expect(modelos.baixados, containsAll(['ko', 'pt']));
      expect(modelos.downloads, 2);
    });

    test('download falhou -> ErroTraducao com motivo', () async {
      modelos.baixarFunciona = false;
      await expectLater(novo().traduzir(['안녕하세요']), throwsA(isA<ErroTraducao>()));
    });

    test('plugin ausente -> exceção (a esteira marca a falha)', () async {
      modelos.erro = pluginAusente;
      await expectLater(novo().traduzir(['안녕하세요']), throwsA(isA<MissingPluginException>()));
    });

    test('tradução suspeita (sem letras / gigante) vira "" e não vai ao cache', () async {
      motor.mapa['뭐'] = '!!!';
      final r = await novo().traduzir(['뭐']);
      expect(r['뭐'], '');
      expect(cache.get('ko|pt|뭐'), isNull);
    });

    test('mesmo idioma: devolve o texto sem baixar nada', () async {
      final r = await novo('en', 'en').traduzir(['hello']);
      expect(r, {'hello': 'hello'});
      expect(modelos.downloads, 0);
      expect(motor.chamadas, 0);
    });
  });

  test('removerDuplicadas: emenda entre faixas', () {
    final r = removerDuplicadas([
      Linha(0, 0, 100, 20, 'a', 0.9),
      Linha(2, 1, 101, 21, 'a', 0.8),
      Linha(0, 100, 100, 120, 'b', 0.9),
    ]);
    expect(r.length, 2);
  });
}

class _MotorEco implements MotorTraducao {
  final List<String> enviados;
  _MotorEco(this.enviados);
  @override
  Future<String> traduzir(String texto) async {
    enviados.add(texto);
    return 'pt: $texto';
  }

  @override
  Future<void> fechar() async {}
}
