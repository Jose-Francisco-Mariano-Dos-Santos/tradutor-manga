// Esteira inteira com peças falsas: estados das páginas, falhas, cache de
// OCR, prioridade e apagar no meio.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';

import 'fakes.dart';

Future<(Processador, AmbienteFalso, Capitulo)> preparar({int paginas = 3, int trilhas = 2}) async {
  final amb = AmbienteFalso(nTrilhas: trilhas);
  final p = Processador(amb);
  await p.iniciar();
  final cap = await p.bib.importar(
    'Cap 1',
    [for (var i = 1; i <= paginas; i++) Entrada('$i.png', () async => png(800, 1200))],
    const Config(origem: 'ko', destino: 'pt'),
  );
  return (p, amb, cap!);
}

void main() {
  test('caminho feliz: todas as páginas ok, originais lidos 1 vez, capítulo pronto', () async {
    final (p, amb, cap) = await preparar();
    p.enfileirar(cap);
    await p.ocioso();
    expect(cap.paginas.values.toSet(), {'ok'});
    expect(cap.status, 'pronto');
    expect(amb.ocr.leituras, 3);
    expect(amb.modelos.downloads, 2); // ko e pt baixados na 1ª vez
    for (final k in cap.chaves) {
      expect(cap.arquivosTraduzidos(k).single.existsSync(), isTrue);
    }
    // estado gravado em disco e recarregável
    expect(Capitulo(cap.dir).paginas, cap.paginas);
    amb.apagar();
  });

  test('REGRESSÃO (9e): com 1 trilha, a página seguinte é lida enquanto a anterior espera a tradução', () async {
    final (p, amb, cap) = await preparar(paginas: 3, trilhas: 1);
    amb.motor.trava = Completer<void>();
    p.enfileirar(cap);
    // sem a esteira de 2 páginas por trilha, a 2ª leitura só começava depois da tradução da 1ª
    for (var i = 0; i < 200 && amb.ocr.leituras < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(amb.ocr.leituras, 2);
    amb.motor.trava!.complete();
    await p.ocioso();
    expect(cap.paginas.values.toSet(), {'ok'});
    expect(p.etapas.keys, containsAll(['abrir', 'ocr', 'analisar', 'traduzir', 'compor']));
    amb.apagar();
  });

  test('refazer reaproveita o OCR salvo (não relê o texto)', () async {
    final (p, amb, cap) = await preparar();
    p.enfileirar(cap);
    await p.ocioso();
    p.refazer(cap, tudo: true);
    await p.ocioso();
    expect(amb.ocr.leituras, 3);
    expect(cap.paginas.values.toSet(), {'ok'});
    expect(cap.versao.values.toSet(), {2});
    amb.apagar();
  });

  test('REGRESSÃO: tradutor do aparelho ausente -> falha_traducao, original na tela e aviso legível', () async {
    final (p, amb, cap) = await preparar();
    amb.modelos.erro = pluginAusente; // o que acontecia no APK release
    p.enfileirar(cap);
    await p.ocioso();
    expect(cap.paginas.values.toSet(), {'falha_traducao'});
    expect(p.aviso, contains('tradutor do aparelho não carregou'));
    expect(p.aviso, isNot(contains('MissingPluginException')));
    for (final k in cap.chaves) {
      expect(cap.arquivosTraduzidos(k).single.existsSync(), isTrue, reason: 'mostra a página original');
    }
    expect(cap.status, 'pronto');
    // corrigido o problema, "tentar de novo as falhas" traduz
    amb.modelos.erro = null;
    p.refazer(cap, tudo: false);
    await p.ocioso();
    expect(cap.paginas.values.toSet(), {'ok'});
    expect(p.aviso, isNull);
    amb.apagar();
  });

  test('sem internet para baixar o idioma -> falha_traducao com motivo', () async {
    final (p, amb, cap) = await preparar(paginas: 1);
    amb.modelos.baixarFunciona = false;
    p.enfileirar(cap);
    await p.ocioso();
    expect(cap.paginas.values.single, 'falha_traducao');
    expect(p.aviso, contains('não consegui baixar o idioma'));
    amb.apagar();
  });

  test('OCR quebrado -> falha_ocr (e não falha_traducao)', () async {
    final (p, amb, cap) = await preparar(paginas: 2);
    amb.ocr.erro = pluginAusente;
    p.enfileirar(cap);
    await p.ocioso();
    expect(cap.paginas.values.toSet(), {'falha_ocr'});
    expect(p.aviso, contains('Leitura do texto falhou'));
    amb.apagar();
  });

  test('página sem texto -> sem_texto, sem chamar o tradutor', () async {
    final (p, amb, cap) = await preparar(paginas: 1);
    amb.ocr.linhas = [];
    p.enfileirar(cap);
    await p.ocioso();
    expect(cap.paginas.values.single, 'sem_texto');
    expect(amb.motor.chamadas, 0);
    amb.apagar();
  });

  test('uma fala que o tradutor recusa não derruba a página', () async {
    final (p, amb, cap) = await preparar(paginas: 1);
    amb.motor.erro = Exception('falhou');
    p.enfileirar(cap);
    await p.ocioso();
    // a única fala falhou: página marcada para tentar de novo
    expect(cap.paginas.values.single, 'falha_traducao');
    amb.apagar();
  });

  test('página na tela passa na frente', () async {
    final (p, amb, cap) = await preparar(paginas: 6, trilhas: 1);
    p.priorizar(cap, '004');
    p.enfileirar(cap);
    await p.ocioso();
    expect(amb.trilhas.single.ordem.first, '004');
    expect(amb.trilhas.single.ordem.toSet().length, 6);
    amb.apagar();
  });

  test('apagar no meio: para, não recria a pasta e não deixa página aberta', () async {
    final (p, amb, cap) = await preparar(paginas: 8, trilhas: 1);
    amb.trilhas.single.atraso = const Duration(milliseconds: 20);
    p.enfileirar(cap);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    p.apagar(cap);
    await p.ocioso();
    expect(cap.dir.existsSync(), isFalse);
    expect(p.bib.capitulos(), isEmpty);
    expect(amb.trilhas.single.abertas, isEmpty);
    amb.apagar();
  });

  test('capítulo interrompido (app fechado) continua ao abrir de novo', () async {
    final amb = AmbienteFalso();
    final p1 = Processador(amb);
    await p1.iniciar();
    final cap = await p1.bib.importar('X', [Entrada('1.png', () async => png(10, 10))], const Config());
    cap!.status = 'processando';
    cap.salvar();
    final p2 = Processador(amb); // "abre o app de novo"
    await p2.iniciar();
    await p2.ocioso();
    expect(p2.bib.capitulo('X')!.paginas.values.single, 'ok');
    amb.apagar();
  });

  test('exportar .cbz em ordem', () async {
    final (p, amb, cap) = await preparar(paginas: 3);
    p.enfileirar(cap);
    await p.ocioso();
    final f = await p.exportar(cap);
    expect(f.existsSync(), isTrue);
    expect(File(f.path).lengthSync(), greaterThan(0));
    amb.apagar();
  });

  group('REGRESSÃO: capítulo "texto fora dos balões" (japonês criado como chinês)', () {
    // o OCR chinês leu só "それでは"/"その後:" e o filtro do chinês jogou fora o kana
    test('kana lido num capítulo em chinês -> alerta para trocar o idioma', () async {
      final amb = AmbienteFalso();
      final p = Processador(amb);
      await p.iniciar();
      amb.ocr.linhas = [Linha(935, 104, 955, 182, 'その後:'), Linha(1238, 533, 1258, 613, 'それでは')];
      final cap = (await p.bib.importar('X', [Entrada('1.png', () async => png(800, 1200))],
          const Config(origem: 'zh-tw', destino: 'pt')))!;
      p.enfileirar(cap);
      await p.ocioso();
      expect(cap.alerta, allOf(contains('japonês'), contains('Chinês tradicional'), contains('Idioma original')));
      expect(Capitulo(cap.dir).alerta, cap.alerta); // gravado no estado.json
      amb.apagar();
    });

    test('trocar o idioma: lê o texto de novo com o OCR certo e o alerta some', () async {
      final amb = AmbienteFalso();
      final p = Processador(amb);
      await p.iniciar();
      amb.ocr.linhas = [Linha(935, 104, 955, 182, 'その後:'), Linha(1238, 533, 1258, 613, 'それでは')];
      final cap = (await p.bib.importar('X', [Entrada('1.png', () async => png(800, 1200))],
          const Config(origem: 'zh-tw', destino: 'pt', tradutor: 'groq')))!;
      p.enfileirar(cap);
      await p.ocioso();
      final antes = amb.ocr.leituras; // letra de 20 px: 1ª leitura já relê ampliada (fase 9a)
      p.mudarIdioma(cap, 'ja');
      await p.ocioso();
      expect(amb.ocr.leituras, antes + 1); // OCR salvo (feito em chinês) descartado; abre já na escala certa
      expect(cap.cfg.origem, 'ja');
      expect(cap.cfg.tradutor, 'groq'); // o resto da configuração fica
      expect(cap.alerta, isEmpty);
      expect(Capitulo(cap.dir).cfg.origem, 'ja');
      amb.apagar();
    });

    test('página de 400 px -> alerta de imagem pequena; idioma certo não alerta', () async {
      final (p, amb, cap) = await preparar(paginas: 1);
      for (final t in amb.trilhas) {
        t.largura = 400;
      }
      p.enfileirar(cap);
      await p.ocioso();
      expect(cap.alerta, contains('400 px'));
      for (final t in amb.trilhas) {
        t.largura = 1280;
      }
      p.refazer(cap, tudo: true);
      await p.ocioso();
      expect(cap.alerta, isEmpty); // coreano lido num capítulo em coreano
      amb.apagar();
    });
  });

  test('refazer no fim do capítulo: as páginas voltam para a fila (não fica "pronto" com pendentes)', () async {
    final (p, amb, cap) = await preparar(paginas: 3, trilhas: 1);
    var vezes = 0;
    // a janela: todas as páginas já saíram, o capítulo ainda está fechando
    amb.ocr.aoFechar = () async {
      if (vezes++ == 0) p.refazer(cap, tudo: true);
    };
    p.enfileirar(cap);
    await p.ocioso();
    expect(cap.paginas.values.toSet(), {'ok'});
    expect(cap.status, 'pronto');
    expect(cap.versao.values.toSet(), {2}); // cada página feita 2 vezes
    amb.apagar();
  });

  test('REGRESSÃO: refazer no meio da rodada (página processada 2 vezes) não vira falha', () async {
    final (p, amb, cap) = await preparar(paginas: 3, trilhas: 1);
    var vezes = 0;
    amb.trilhas.single.aoCompor = (k) {
      if (k == '002' && vezes++ == 0) p.refazer(cap, tudo: true); // 001 (pronta) volta para a fila desta rodada
    };
    p.enfileirar(cap);
    await p.ocioso().timeout(const Duration(seconds: 10));
    expect(cap.paginas.values.toSet(), {'ok'});
    expect(cap.versao['001'], greaterThanOrEqualTo(2));
    amb.apagar();
  });

  test('REGRESSÃO: refazer enquanto a própria página está sendo feita não se perde', () async {
    final (p, amb, cap) = await preparar(paginas: 2, trilhas: 1);
    var vezes = 0;
    amb.trilhas.single.aoCompor = (k) {
      if (k == '001' && vezes++ == 0) p.refazer(cap, tudo: true); // 001 ainda em andamento
    };
    p.enfileirar(cap);
    await p.ocioso().timeout(const Duration(seconds: 10));
    expect(cap.paginas.values.toSet(), {'ok'});
    expect(cap.versao['001'], 2, reason: 'o pedido de refazer vale para a página em andamento');
    amb.apagar();
  });

  test('memória: páginas gigantes (webtoon) não abrem juntas; páginas comuns sim', () async {
    final (p, amb, cap) = await preparar(paginas: 4, trilhas: 2);
    for (final t in amb.trilhas) {
      t.atraso = const Duration(milliseconds: 20);
    }
    for (final k in cap.chaves) {
      cap.dims[k] = [800, 20000]; // 16 MP cada: duas passam do teto
    }
    p.enfileirar(cap);
    await p.ocioso().timeout(const Duration(seconds: 10));
    expect(cap.paginas.values.toSet(), {'ok'});
    expect(amb.trilhas.map((t) => t.maxAbertas).reduce((a, b) => a + b), lessThanOrEqualTo(2));
    expect(amb.trilhas.every((t) => t.maxAbertas <= 1), isTrue);

    final (p2, amb2, cap2) = await preparar(paginas: 6, trilhas: 2);
    for (final t in amb2.trilhas) {
      t.atraso = const Duration(milliseconds: 20);
    }
    p2.enfileirar(cap2);
    await p2.ocioso();
    expect(amb2.trilhas.any((t) => t.maxAbertas == 2), isTrue, reason: 'página comum: 2 por trilha');
    amb.apagar();
    amb2.apagar();
  });
}
