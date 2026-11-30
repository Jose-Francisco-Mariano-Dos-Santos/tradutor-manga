// Teste no aparelho/emulador com tudo de verdade: OCR e tradução (ML Kit),
// isolates com OpenCV, texto desenhado na GPU e o código passando pelo R8
// (rode em --profile: é release com as ferramentas de teste).
//
// As páginas são geradas aqui mesmo (texto coreano desenhado com a fonte do
// sistema): funciona em qualquer celular, sem copiar arquivos.
// Roda no app de teste (…tradutor_manga.teste): não mexe no app normal.
// ignore_for_file: avoid_print
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/dados/pacote.dart';
import 'package:tradutor_manga/dados/preferencias.dart';
import 'package:tradutor_manga/servicos/compartilhar/cliente.dart';
import 'package:tradutor_manga/servicos/compartilhar/servidor.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/servicos/tradutor.dart';

const _falas = [
  ['안녕하세요!', '오늘 날씨가 좋네요.'],
  ['어디 가는 거야?', '같이 가자!'],
  ['정말 고마워.', '다음에 또 보자.'],
  ['이건 비밀이야.', '아무한테도 말하지 마.'],
  ['배고파...', '밥 먹으러 가자.'],
  ['조심해!', '뒤에 누가 있어!'],
];

/// Página 800x1200 de mangá: 2 quadros, balão com 2 falas e uma hachura.
Future<List<int>> gerarPagina(int n) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(const Rect.fromLTWH(0, 0, 800, 1200), Paint()..color = const Color(0xFFFFFFFF));
  final traco = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4
    ..color = const Color(0xFF000000);
  for (var q = 0; q < 2; q++) {
    final y0 = 40.0 + q * 580;
    c.drawRect(Rect.fromLTWH(30, y0, 740, 540), traco);
    for (var k = 0; k < 700; k += 14) {
      c.drawLine(Offset(40.0 + k, y0 + 400), Offset(40.0 + k - 120, y0 + 530),
          Paint()
            ..color = const Color(0xFF969696)
            ..strokeWidth = 2);
    }
    final bx = 80.0 + (q % 2) * 330, by = y0 + 50;
    final balao = Rect.fromLTWH(bx, by, 340, 210);
    c.drawOval(balao, Paint()..color = const Color(0xFFFFFFFF));
    c.drawOval(balao, traco);
    final f = _falas[(n * 2 + q) % _falas.length];
    for (var j = 0; j < f.length; j++) {
      final tp = TextPainter(
        text: TextSpan(text: f[j], style: const TextStyle(fontSize: 30, color: Color(0xFF000000), fontWeight: FontWeight.bold)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(c, Offset(bx + 170 - tp.width / 2, by + 60 + j * 46));
    }
  }
  final img = await rec.endRecording().toImage(800, 1200);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capítulo em coreano: lê, traduz e desenha (ML Kit real, R8 ligado)', (t) async {
    await t.runAsync(() async {
      await processador.iniciar();
      // REGRESSÃO R8: o plugin de tradução precisa existir (antes: MissingPluginException)
      expect(await GerenciadorMlKit().baixado('en'), isTrue);

      final tmp = await getTemporaryDirectory();
      final paginas = <Entrada>[];
      for (var i = 0; i < 4; i++) {
        final f = File('${tmp.path}/pag_$i.png')..writeAsBytesSync(await gerarPagina(i));
        paginas.add(Entrada('${i + 1}.png', f.readAsBytes, f.path));
      }
      final cap = (await processador.bib.importar(
          'teste ${DateTime.now().millisecondsSinceEpoch}', paginas, const Config(origem: 'ko', destino: 'pt')))!;

      // 1ª rodada inclui baixar os modelos de tradução; a 2ª mede a velocidade
      for (final rodada in ['1ª (com download dos idiomas)', '2ª (refazer, sem cache de OCR)']) {
        if (rodada.startsWith('2')) {
          for (final k in cap.chaves) {
            File('${cap.dir.path}/ocr/$k.json').deleteSync();
          }
          processador.tempos.clear();
          processador.etapas.clear();
          processador.refazer(cap, tudo: true);
        } else {
          processador.enfileirar(cap);
        }
        final sw = Stopwatch()..start();
        await processador.ocioso().timeout(const Duration(minutes: 8));
        print('RODADA $rodada: ${cap.paginas.length} páginas em ${sw.elapsedMilliseconds} ms; '
            'latência por página ${processador.tempos} ms; paralelo=${processador.paralelo}');
        print('ETAPAS ${processador.resumoEtapas()}');
        print('ESTADOS ${cap.paginas} AVISO ${processador.aviso}');
      }
      for (final k in cap.chaves) {
        print('OCR $k: ${cap.ocrSalvo(k)!.map((l) => l.texto).join(' | ')}');
      }
      expect(cap.paginas.values.toSet(), {'ok'});
      expect(processador.aviso, isNull);

      // REGRESSÃO (tradutor real): "Where am I?.." virava "Onde eu sou?"
      final tr = Tradutor('en', 'pt', processador.cacheTrad);
      final onde = (await tr.traduzir(['Where am I?..']))['Where am I?..']!;
      print('TRADUCAO "Where am I?.." -> "$onde"');
      expect(onde.toLowerCase(), contains('estou'));
      await tr.fechar();
      // cópia da saída onde o adb consegue ler (pasta externa do app de teste)
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        for (final f in cap.dir.listSync().whereType<File>().where((f) => f.path.endsWith('.jpg'))) {
          f.copySync('${ext.path}/${f.uri.pathSegments.last}');
        }
        print('SAIDA ${ext.path}');
      }
    });
  });

  // Fase 9 no aparelho: letra miúda e texto colorido (ampliação + repescagem com o
  // ML Kit de verdade) e balão cortado entre duas páginas (sem travar).
  testWidgets('letra miúda, texto colorido e balão cortado (fase 9)', (t) async {
    await t.runAsync(() async {
      Future<File> pagina(String nome, void Function(Canvas c) desenhar) async {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec);
        c.drawRect(const Rect.fromLTWH(0, 0, 800, 1200), Paint()..color = const Color(0xFFFFFFFF));
        desenhar(c);
        final im = await rec.endRecording().toImage(800, 1200);
        final png = await im.toByteData(format: ui.ImageByteFormat.png);
        final tmp = await getTemporaryDirectory();
        return File('${tmp.path}/$nome.png')..writeAsBytesSync(png!.buffer.asUint8List());
      }

      void texto(Canvas c, String s, double x, double y, double tam, Color cor) {
        (TextPainter(
          text: TextSpan(text: s, style: TextStyle(fontSize: tam, color: cor)),
          textDirection: TextDirection.ltr,
        )..layout())
            .paint(c, Offset(x, y));
      }

      final miuda = await pagina('miuda', (c) {
        for (var j = 0; j < 3; j++) {
          texto(c, _falas[j][0], 120, 200.0 + j * 18, 11, const Color(0xFF000000));
        }
        c.drawRect(const Rect.fromLTWH(100, 600, 420, 90), Paint()..color = const Color(0xFFFFE040));
        texto(c, '정말 고마워. 다음에 또 보자.', 120, 625, 26, const Color(0xFFD02020));
      });
      final cima = await pagina('cima', (c) => texto(c, '오늘은 정말', 300, 1160, 28, const Color(0xFF000000)));
      final baixo = await pagina('baixo', (c) => texto(c, '즐거웠어', 310, 6, 28, const Color(0xFF000000)));
      final cap = (await processador.bib.importar('fase 9 ${DateTime.now().millisecondsSinceEpoch}', [
        for (final (i, f) in [miuda, cima, baixo].indexed) Entrada('${i + 1}.png', f.readAsBytes, f.path)
      ], const Config(origem: 'ko', destino: 'pt')))!;
      processador.etapas.clear();
      processador.enfileirar(cap);
      await processador.ocioso().timeout(const Duration(minutes: 5));
      print('FASE9 ETAPAS ${processador.resumoEtapas()}');
      print('FASE9 ESTADOS ${cap.paginas}');
      for (final k in cap.chaves) {
        print('FASE9 OCR $k: ${cap.ocrSalvo(k)!.map((l) => '${l.texto}@${l.y1}').join(' | ')}');
      }
      final lidas = cap.ocrSalvo(cap.chaves.first)!.map((l) => l.texto).join(' ');
      expect(lidas, contains('고마워'), reason: 'texto colorido');
      expect(RegExp('[가-힯]').allMatches(lidas).length, greaterThan(15), reason: 'letra de 11 px');
      expect(cap.paginas.values.toSet().difference({'ok', 'sem_texto'}), isEmpty);
    });
  });

  // Fase 7 no aparelho: servidor HTTP do link (dart:io no Android), pelo IP
  // da Wi-Fi, e o pacote recebido numa segunda biblioteca.
  testWidgets('link na Wi-Fi: servidor no celular, lista e pacote', (t) async {
    await t.runAsync(() async {
      final cap = processador.bib.visiveis().first;
      final srv = await processador.servidor(Escopo(capitulos: {cap.nome}), 'teste');
      await srv.iniciar();
      final ips = await enderecosLocais();
      print('LINK IPs $ips');
      final link = Uri.parse(srv.link(ips.firstOrNull ?? '127.0.0.1'));
      final cli = ClienteCompartilhar();
      final lista = await cli.lista(link);
      expect(lista.capitulos.single.id, cap.id);
      final outra = Biblioteca(Directory('${(await getTemporaryDirectory()).path}/outra_${DateTime.now().millisecondsSinceEpoch}'));
      final f = File('${(await getTemporaryDirectory()).path}/recebido_${cap.id}.cbz');
      await cli.baixar(link, cap.id, f);
      final r = await importarPacote(outra, f.path);
      expect(r.novos, hasLength(1));
      expect(outra.capitulo(r.novos.single)!.paginas, cap.paginas);
      cli.fechar();
      await srv.parar();
      outra.raiz.deleteSync(recursive: true);
      f.deleteSync();
    });
  });

  // Tradutores online de verdade (HTTPS, Keystore, R8). Sem chave real: os
  // servidores precisam recusar a chave falsa com mensagem legível e a página
  // cai no ML Kit. Com chave (--dart-define=GROQ_KEY=... / DEEPL_KEY=...),
  // traduz de verdade.
  testWidgets('tradutores online: cofre, HTTPS real, erro legível e reserva no ML Kit', (t) async {
    await t.runAsync(() async {
      // cofre do Android (flutter_secure_storage) passando pelo R8
      final cofre = CofreSeguro();
      await cofre.gravar('teste_integracao', 'valor-123');
      expect(await cofre.ler('teste_integracao'), 'valor-123');
      await cofre.apagar('teste_integracao');
      expect(await cofre.ler('teste_integracao'), isNull);

      for (final (id, chave) in [('groq', 'gsk_chave_falsa_teste'), ('deepl', 'chave-falsa:fx')]) {
        final m = criarMotorOnline(id, 'ko', 'pt', chave, '');
        try {
          await m.traduzirLote(['안녕하세요']);
          fail('$id aceitou chave falsa');
        } on ErroTraducao catch (e) {
          print('ERRO $id (chave falsa): ${e.mensagem} [${e.status}]');
          expect(e.status, anyOf(401, 403));
          expect(e.mensagem, contains('chave inválida'));
        } finally {
          await m.fechar();
        }
      }

      final dir = await getTemporaryDirectory();
      final cache = CacheTraducao(File('${dir.path}/cache_integracao.jsonl'))..limpar();
      final tr = Tradutor('ko', 'pt', cache, online: [criarMotorOnline('groq', 'ko', 'pt', 'gsk_falsa', '')]);
      final r = await tr.traduzir(['안녕하세요!', '같이 가자!']);
      print('RESERVA ${tr.aviso} -> $r');
      expect(r.values.every((v) => v.isNotEmpty), isTrue);
      expect(tr.aviso, allOf(contains('Groq: chave inválida'), contains('usando No aparelho')));
      await tr.fechar();

      for (final id in ['groq', 'deepl']) {
        final chave = id == 'groq' ? const String.fromEnvironment('GROQ_KEY') : const String.fromEnvironment('DEEPL_KEY');
        if (chave.isEmpty) continue;
        final real = Tradutor('ko', 'pt', cache, online: [criarMotorOnline(id, 'ko', 'pt', chave, '')]);
        final sw = Stopwatch()..start();
        final falas = [for (final p in _falas) ...p];
        final x = await real.traduzir(falas);
        print('REAL $id em ${sw.elapsedMilliseconds} ms (aviso: ${real.aviso})');
        for (final f in falas) {
          print('  $f -> ${x[f]}');
        }
        expect(real.aviso, isNull);
        expect(x.values.every((v) => v.isNotEmpty), isTrue);
        await real.fechar();
      }
      cache.limpar();
    });
  });
}
