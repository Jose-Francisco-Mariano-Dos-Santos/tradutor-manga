// Tradutores online com respostas HTTP falsas (MockClient): formato do
// pedido, lote da página, erros legíveis, reserva para o próximo motor/ML Kit
// e a chave da API nunca gravada em arquivo.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/dados/preferencias.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/servicos/traducao/deepl.dart';
import 'package:tradutor_manga/servicos/traducao/gemini.dart';
import 'package:tradutor_manga/servicos/traducao/groq.dart';
import 'package:tradutor_manga/servicos/traducao/libretranslate.dart';
import 'package:tradutor_manga/servicos/traducao/llm.dart';
import 'package:tradutor_manga/servicos/traducao/microsoft.dart';
import 'package:tradutor_manga/servicos/tradutor.dart';

import 'fakes.dart';

/// Guarda os pedidos e responde com [responder].
class Servidor {
  final pedidos = <http.Request>[];
  http.Response Function(http.Request) responder;
  Servidor(this.responder);
  late final cliente = MockClient((r) async {
    pedidos.add(r);
    return responder(r);
  });
  Map get ultimoJson => jsonDecode(pedidos.last.body) as Map;
}

http.Response json(Object o, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(o)), status, headers: {'content-type': 'application/json'});

/// Resposta da Groq com o conteúdo [conteudo] (string JSON).
http.Response groq(Object conteudo) => json({
      'choices': [
        {
          'message': {'content': conteudo is String ? conteudo : jsonEncode(conteudo)}
        }
      ]
    });

/// Fala numerada que o LLM recebeu na última mensagem do usuário.
Map falasDoPedido(Map corpo) {
  final usuario = (corpo['messages'] as List).last['content'] as String;
  return jsonDecode(usuario.substring(usuario.lastIndexOf('{'))) as Map;
}

void main() {
  group('Groq', () {
    test('página inteira num pedido, numerada, com chave no cabeçalho e modo JSON', () async {
      final s = Servidor((r) => groq({'1': 'Olá', '2': 'Tudo bem?'}));
      final m = MotorGroq('ko', 'pt', ' gsk_123 ', cliente: s.cliente);
      final r = await m.traduzirLote(['안녕', '잘 지내?'], contexto: [('철수야', 'Cheolsu')]);
      expect(r, ['Olá', 'Tudo bem?']);
      expect(s.pedidos, hasLength(1));
      final p = s.pedidos.single;
      expect(p.url.toString(), 'https://api.groq.com/openai/v1/chat/completions');
      expect(p.headers['Authorization'], 'Bearer gsk_123');
      final c = s.ultimoJson;
      expect(c['model'], 'openai/gpt-oss-120b');
      expect(c['response_format'], {'type': 'json_object'});
      expect(falasDoPedido(c), {'1': '안녕', '2': '잘 지내?'});
      expect((c['messages'] as List).first['content'], contains('coreano para português do Brasil'));
      expect((c['messages'] as List).last['content'], contains('"철수야" → "Cheolsu"'));
    });

    test('id que faltou na resposta é refeito sozinho', () async {
      final s = Servidor((r) {
        final f = falasDoPedido(jsonDecode(r.body) as Map);
        return f.length == 2 ? groq({'1': 'Um'}) : groq({'1': 'Dois'});
      });
      final r = await MotorGroq('en', 'pt', 'k', cliente: s.cliente).traduzirLote(['One', 'Two']);
      expect(r, ['Um', 'Dois']);
      expect(s.pedidos, hasLength(2));
      expect(falasDoPedido(s.ultimoJson), {'1': 'Two'});
    });

    test('resposta com texto e cercas em volta do JSON', () async {
      final s = Servidor((r) => groq('Claro!\n```json\n{"1": "Oi"}\n```'));
      expect(await MotorGroq('en', 'pt', 'k', cliente: s.cliente).traduzirLote(['Hi']), ['Oi']);
    });

    test('modelo trocado pelo usuário; sem reasoning_effort fora do gpt-oss', () async {
      final s = Servidor((r) => groq({'1': 'Oi'}));
      await MotorGroq('en', 'pt', 'k', modelo: 'llama-3.3-70b-versatile', cliente: s.cliente).traduzir('Hi');
      expect(s.ultimoJson['model'], 'llama-3.3-70b-versatile');
      expect(s.ultimoJson.containsKey('reasoning_effort'), isFalse);
    });

    test('página longa vira vários pedidos', () async {
      final s = Servidor((r) {
        final f = falasDoPedido(jsonDecode(r.body) as Map);
        return groq({for (final k in f.keys) k: 'pt ${f[k]}'});
      });
      final textos = [for (var i = 0; i < 90; i++) 'fala $i'];
      final r = await MotorGroq('en', 'pt', 'k', cliente: s.cliente).traduzirLote(textos);
      expect(r, [for (final t in textos) 'pt $t']);
      expect(s.pedidos, hasLength(3));
    });
  });

  test('Gemini: chave no cabeçalho, modelo na URL, ignora "pensamentos"', () async {
    final s = Servidor((r) => json({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'pensando...', 'thought': true},
                  {'text': '{"1": "Oi"}'}
                ]
              }
            }
          ]
        }));
    final r = await MotorGemini('en', 'pt', 'AIza', cliente: s.cliente).traduzirLote(['Hi']);
    expect(r, ['Oi']);
    final p = s.pedidos.single;
    expect(p.url.path, '/v1beta/models/gemini-flash-latest:generateContent');
    expect(p.headers['x-goog-api-key'], 'AIza');
    expect(p.url.queryParameters, isEmpty); // chave fora da URL (não vai para logs)
    expect(s.ultimoJson['generationConfig']['responseMimeType'], 'application/json');
  });

  group('DeepL', () {
    test('chave :fx usa o servidor grátis; lote, idiomas e contexto', () async {
      final s = Servidor((r) => json({
            'translations': [
              {'text': 'Olá'},
              {'text': 'Tchau'}
            ]
          }));
      final m = MotorDeepl('ko', 'pt', 'abc:fx', cliente: s.cliente);
      expect(await m.traduzirLote(['안녕', '잘 가'], contexto: [('철수', 'Cheolsu')]), ['Olá', 'Tchau']);
      final p = s.pedidos.single;
      expect(p.url.toString(), 'https://api-free.deepl.com/v2/translate');
      expect(p.headers['Authorization'], 'DeepL-Auth-Key abc:fx');
      expect(s.ultimoJson, {
        'text': ['안녕', '잘 가'],
        'source_lang': 'KO',
        'target_lang': 'PT-BR',
        'context': '철수',
      });
    });

    test('chave paga usa api.deepl.com; consumo do mês', () async {
      final s = Servidor((r) => json({'character_count': 1200, 'character_limit': 500000}));
      final m = MotorDeepl('en', 'pt', 'paga', cliente: s.cliente);
      expect(await m.uso(), (1200, 500000));
      expect(s.pedidos.single.url.toString(), 'https://api.deepl.com/v2/usage');
      expect(s.pedidos.single.method, 'GET');
    });

    test('456 -> "cota do mês esgotada" com o código', () async {
      final s = Servidor((r) => json({'message': 'Quota exceeded'}, 456));
      await expectLater(
          MotorDeepl('en', 'pt', 'k:fx', cliente: s.cliente).traduzirLote(['Hi']),
          throwsA(isA<ErroTraducao>()
              .having((e) => e.mensagem, 'mensagem', 'DeepL: cota do mês esgotada')
              .having((e) => e.status, 'status', 456)));
    });
  });

  test('Microsoft: idiomas na URL, região no cabeçalho, várias falas', () async {
    final s = Servidor((r) => json([
          {
            'translations': [
              {'text': 'Olá', 'to': 'pt'}
            ]
          },
          {
            'translations': [
              {'text': 'Tchau', 'to': 'pt'}
            ]
          }
        ]));
    final r = await MotorMicrosoft('zh', 'pt', 'k', regiao: 'brazilsouth', cliente: s.cliente).traduzirLote(['你好', '再见']);
    expect(r, ['Olá', 'Tchau']);
    final p = s.pedidos.single;
    expect(p.url.queryParameters, {'api-version': '3.0', 'from': 'zh-Hans', 'to': 'pt'});
    expect(p.headers['Ocp-Apim-Subscription-Key'], 'k');
    expect(p.headers['Ocp-Apim-Subscription-Region'], 'brazilsouth');
    expect(jsonDecode(p.body), [
      {'Text': '你好'},
      {'Text': '再见'}
    ]);
  });

  test('LibreTranslate: servidor próprio, lista em "q", sem chave', () async {
    final s = Servidor((r) => json({
          'translatedText': ['Olá', 'Tchau']
        }));
    final r = await MotorLibre('en', 'pt', '', servidor: 'http://192.168.0.10:5000/', cliente: s.cliente)
        .traduzirLote(['Hi', 'Bye']);
    expect(r, ['Olá', 'Tchau']);
    expect(s.pedidos.single.url.toString(), 'http://192.168.0.10:5000/translate');
    expect(s.ultimoJson, {
      'q': ['Hi', 'Bye'],
      'source': 'en',
      'target': 'pt',
      'format': 'text'
    });
    await expectLater(MotorLibre('en', 'pt', '', servidor: 'nada').traduzir('Hi'), throwsA(isA<ErroTraducao>()));
  });

  group('erros legíveis', () {
    Future<String> erro(http.Response Function(http.Request) r) async {
      try {
        await MotorGroq('en', 'pt', 'k', cliente: Servidor(r).cliente).traduzirLote(['Hi']);
      } catch (e) {
        return mensagemDeErro(e);
      }
      return 'sem erro';
    }

    test('chave inválida, limite, servidor fora, resposta estranha', () async {
      expect(await erro((_) => json({'error': {'message': 'Invalid API Key'}}, 401)),
          'Groq: chave inválida ou sem permissão: Invalid API Key');
      expect(await erro((_) => json({}, 429)), 'Groq: limite de pedidos atingido (cota grátis); tente mais tarde');
      expect(await erro((_) => http.Response('', 503)), 'Groq: servidor fora do ar (erro 503)');
      expect(await erro((_) => http.Response('<html>', 200)), 'Groq: resposta inválida do servidor');
      expect(await erro((_) => json({'x': 1})), 'Groq: resposta em formato inesperado');
    });

    test('sem internet', () async {
      final c = MockClient((_) async => throw http.ClientException('Failed host lookup'));
      await expectLater(MotorDeepl('en', 'pt', 'k', cliente: c).traduzir('Hi'),
          throwsA(isA<ErroTraducao>().having((e) => e.mensagem, 'mensagem', 'DeepL: sem internet')));
    });
  });

  group('Tradutor com cadeia de motores', () {
    late Directory dir;
    late CacheTraducao cache;
    late ModelosFalsos modelos;
    late MotorFalso mlkit;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('trad_on_');
      cache = CacheTraducao(File('${dir.path}/c.jsonl'));
      modelos = ModelosFalsos();
      mlkit = MotorFalso();
    });
    tearDown(() => dir.deleteSync(recursive: true));
    Tradutor novo(List<MotorTraducao> online) =>
        Tradutor('ko', 'pt', cache, modelos: modelos, motor: (_, _) => mlkit, online: online);

    test('o primeiro online traduz a página num lote só; ML Kit nem baixa', () async {
      final g = OnlineFalso('groq');
      final t = novo([g, OnlineFalso('deepl')]);
      final r = await t.traduzir(['안녕', '잘 가']);
      expect(r, {'안녕': 'groq: 안녕', '잘 가': 'groq: 잘 가'});
      expect(g.lotes, [
        ['안녕', '잘 가']
      ]);
      expect(t.aviso, isNull);
      expect(modelos.downloads, 0);
      expect(mlkit.chamadas, 0);
    });

    test('falhou -> próximo motor, com aviso legível', () async {
      final g = OnlineFalso('groq')..erro = const ErroTraducao('Groq: sem internet');
      final t = novo([g, OnlineFalso('deepl')]);
      expect(await t.traduzir(['안녕']), {'안녕': 'deepl: 안녕'});
      expect(t.aviso, 'Groq: sem internet → usando DeepL');
    });

    test('todos os online falharam -> ML Kit no aparelho', () async {
      final t = novo([
        OnlineFalso('groq')..erro = const ErroTraducao('Groq: x'),
        OnlineFalso('deepl')..erro = const ErroTraducao('DeepL: y'),
      ]);
      expect(await t.traduzir(['안녕하세요']), {'안녕하세요': 'Olá'});
      expect(t.aviso, 'Groq: x · DeepL: y → usando No aparelho (ML Kit)');
    });

    test('nenhum funcionou -> exceção com todos os motivos', () async {
      modelos.baixarFunciona = false;
      final t = novo([OnlineFalso('groq')..erro = const ErroTraducao('Groq: sem internet')]);
      await expectLater(
          t.traduzir(['안녕']),
          throwsA(isA<ErroTraducao>().having((e) => e.mensagem, 'mensagem',
              allOf(contains('Groq: sem internet'), contains('não consegui baixar')))));
    });

    test('fala que voltou vazia vai para o próximo motor', () async {
      final g = _Parcial();
      final t = novo([g, OnlineFalso('deepl')]);
      expect(await t.traduzir(['a 1', 'b 2']), {'a 1': 'Um', 'b 2': 'deepl: b 2'});
    });

    test('cache separado por motor: 2ª vez não pede de novo', () async {
      final g = OnlineFalso('groq');
      await novo([g]).traduzir(['안녕']);
      await novo([g]).traduzir(['안녕']);
      expect(g.lotes, hasLength(1));
      // o ML Kit não reaproveita a tradução da Groq (e vice-versa)
      expect(await novo([]).traduzir(['안녕']), {'안녕': 'tradução de 안녕'});
    });

    test('chave inválida (401) desliga o motor no resto do capítulo', () async {
      final g = OnlineFalso('groq')..erro = const ErroTraducao('Groq: chave', status: 401);
      final t = novo([g, OnlineFalso('deepl')]);
      await t.traduzir(['a']);
      await t.traduzir(['b']);
      expect(g.lotes, hasLength(1));
    });

    test('contexto: falas já traduzidas do capítulo vão junto na próxima página', () async {
      final g = OnlineFalso('groq');
      final t = novo([g]);
      await t.traduzir(['철수야']);
      await t.traduzir(['안녕']);
      expect(g.contextos.last, [('철수야', 'groq: 철수야')]);
    });

    test('fechar fecha os online', () async {
      final g = OnlineFalso('groq');
      await novo([g]).fechar();
      expect(g.fechado, isTrue);
    });
  });

  group('Preferências', () {
    late Directory dir;
    late CofreMemoria cofre;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('prefs_');
      cofre = CofreMemoria();
    });
    tearDown(() => dir.deleteSync(recursive: true));
    Preferencias abrir() => Preferencias(File('${dir.path}/tradutores.json'), cofre);

    test('ordem, extras e recarga; chave só no cofre', () async {
      final p = abrir();
      await p.guardarChave('deepl', ' segredo-123:fx ');
      await p.guardarChave('groq', 'gsk_segredo');
      p
        ..ligar('deepl', true)
        ..ligar('groq', true)
        ..subir('groq')
        ..mudarExtra('groq', 'llama-3.3-70b-versatile');
      final q = abrir();
      expect(q.cadeia, ['groq', 'deepl']);
      expect(q.padrao, 'groq');
      expect(q.extra('groq'), 'llama-3.3-70b-versatile');
      expect(q.extra('gemini'), 'gemini-flash-latest');
      expect(await q.chave('deepl'), 'segredo-123:fx');
      final arquivo = File('${dir.path}/tradutores.json').readAsStringSync();
      expect(arquivo, isNot(contains('segredo')));
      await q.guardarChave('deepl', '');
      expect(cofre.m.containsKey('chave_deepl'), isFalse);
    });

    test('ordem por capítulo e motores sem chave ficam de fora', () async {
      final p = abrir()
        ..ligar('groq', true)
        ..ligar('deepl', true)
        ..ligar('libre', true);
      expect(p.ordemPara(''), ['groq', 'deepl', 'libre']);
      expect(p.ordemPara('deepl'), ['deepl', 'groq', 'libre']);
      expect(p.ordemPara('mlkit'), isEmpty);
      await p.guardarChave('deepl', 'k');
      final m = await p.motores('', 'ko', 'pt');
      expect([for (final x in m) x.id], ['deepl', 'libre']); // groq sem chave; libre não exige
    });

    test('arquivo corrompido ou motor desconhecido: começa vazio', () {
      File('${dir.path}/tradutores.json').writeAsStringSync('{"cadeia": ["groq", "inventado"]}');
      expect(abrir().cadeia, ['groq']);
      File('${dir.path}/tradutores.json').writeAsStringSync('{lixo');
      expect(abrir().padrao, 'mlkit');
    });
  });

  test('Config: motor do capítulo vai e volta do estado.json', () {
    const c = Config(origem: 'ja', tradutor: 'groq');
    expect(Config.fromJson(c.toJson()).tradutor, 'groq');
    expect(Config.fromJson(const Config().toJson()).tradutor, '');
  });

  test('esteira: capítulo com Groq traduz pela internet e a chave não vai para nenhum arquivo', () async {
    final amb = AmbienteFalso();
    final s = Servidor((r) {
      final f = falasDoPedido(jsonDecode(r.body) as Map);
      return groq({for (final k in f.keys) k: 'groq ${f[k]}'});
    });
    amb.cliente = s.cliente;
    final p = Processador(amb);
    await p.iniciar();
    await p.prefs.guardarChave('groq', 'gsk_SEGREDO_UNICO');
    p.prefs.ligar('groq', true);
    final cap = (await p.bib.importar('Cap', [Entrada('1.png', () async => png(800, 1200))],
        const Config(origem: 'ko', destino: 'pt', tradutor: 'groq')))!;
    p.enfileirar(cap);
    await p.ocioso();
    expect(cap.paginas.values.toSet(), {'ok'});
    expect([for (final m in amb.ultimosOnline) m.id], ['groq']);
    expect(s.pedidos, isNotEmpty);
    expect(amb.motor.chamadas, 0); // ML Kit não foi usado
    expect(p.aviso, isNull);
    p.cacheTrad.gravar();
    final exportado = await p.exportar(cap);
    for (final f in amb.raiz.listSync(recursive: true).whereType<File>()) {
      expect(String.fromCharCodes(f.readAsBytesSync()), isNot(contains('SEGREDO')), reason: f.path);
    }
    expect(exportado.existsSync(), isTrue);
    amb.apagar();
  });

  test('esteira: capítulo "só no aparelho" não usa motor online', () async {
    final amb = AmbienteFalso();
    final p = Processador(amb);
    await p.iniciar();
    await p.prefs.guardarChave('groq', 'k');
    p.prefs.ligar('groq', true);
    final cap = (await p.bib.importar('Cap', [Entrada('1.png', () async => png(800, 1200))],
        const Config(tradutor: 'mlkit')))!;
    p.enfileirar(cap);
    await p.ocioso();
    expect(amb.ultimosOnline, isEmpty);
    expect(cap.paginas.values.toSet(), {'ok'});
    amb.apagar();
  });

  test('prompt pede JSON com as mesmas chaves', () {
    expect(promptSistema('ja', 'es'), allOf(contains('japonês para espanhol'), contains('JSON')));
  });
}

/// Traduz só a 1ª fala do lote.
class _Parcial extends MotorTraducao {
  @override
  String get id => 'groq';
  @override
  Future<String> traduzir(String texto) async => '';
  @override
  Future<List<String>> traduzirLote(List<String> textos, {List<Par> contexto = const []}) async =>
      [for (var i = 0; i < textos.length; i++) i == 0 ? 'Um' : ''];
}
