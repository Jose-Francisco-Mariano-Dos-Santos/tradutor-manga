// Teste no aparelho/emulador: OCR e tradução reais (ML Kit), isolates com
// OpenCV e texto desenhado na GPU. Páginas em /data/local/tmp/tm (adb push).
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capítulo em coreano: lê, traduz e desenha', (t) async {
    await t.runAsync(() async {
      await processador.iniciar();
      final dir = Directory('/data/local/tmp/tm');
      final arqs = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      expect(arqs, isNotEmpty);
      final cap = await processador.bib.importar(
          'teste ${DateTime.now().millisecondsSinceEpoch}',
          [for (final f in arqs) Entrada(f.uri.pathSegments.last, f.readAsBytes, f.path)],
          const Config(origem: 'ko', destino: 'pt'));
      // 1ª rodada inclui baixar os modelos de tradução; a 2ª mede a velocidade
      for (final rodada in ['1ª (com download dos idiomas)', '2ª (refazer, sem cache de OCR)']) {
        if (rodada.startsWith('2')) {
          for (final k in cap!.chaves) {
            File('${cap.dir.path}/ocr/$k.json').deleteSync();
          }
          processador.tempos.clear();
          processador.refazer(cap, tudo: true);
        } else {
          processador.enfileirar(cap!);
        }
        final sw = Stopwatch()..start();
        while (cap.ativo || cap.paginas.values.contains('pendente')) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (sw.elapsed.inMinutes > 8) fail('demorou demais');
        }
        print('RODADA $rodada: ${cap.paginas.length} páginas em ${sw.elapsedMilliseconds} ms; '
            'por página (latência) ${processador.tempos}; paralelo=${processador.paralelo}');
        print('ESTADOS ${cap.paginas}');
      }
      for (final k in cap!.chaves) {
        final ocr = cap.ocrSalvo(k)!;
        print('OCR $k: ${ocr.map((l) => l.texto).join(' | ')}');
      }
      // cópia da saída onde o adb consegue ler (pasta externa do app)
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        for (final f in cap.dir.listSync().whereType<File>().where((f) => f.path.endsWith('.jpg'))) {
          f.copySync('${ext.path}/${f.uri.pathSegments.last}');
        }
        print('SAIDA ${ext.path}');
      }
      expect(cap.paginas.values.where((v) => v == 'ok').length, cap.paginas.length);
    });
  });
}
