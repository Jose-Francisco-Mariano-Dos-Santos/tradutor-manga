import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/mascara.dart';
import 'package:tradutor_manga/servicos/trabalhador.dart';

import 'pipeline_test.dart' show lerPpm;

// Precisa da biblioteca nativa: DARTCV_LIB_PATH=.../libdartcv.so flutter test test/opencv_test.dart
// (no Android ela é testada pelo integration_test/app_test.dart).
final _semOpencv = Platform.environment['DARTCV_LIB_PATH'] == null;

void main() {
  test('OpenCV: grava tiles JPEG e decodifica de volta', () {
    final img = lerPpm('test/fixtures/pagina.ppm.gz');
    final dir = Directory.systemTemp.createTempSync('tiles');
    final nomes = gravarTiles(img, dir.path, '001', 90);
    expect(nomes, ['001_0.jpg']); // 3000 px cabe em 1 tile
    final alta = Img.vazia(300, 9000)..px.fillRange(0, 300 * 9000 * 3, 200);
    final n2 = gravarTiles(alta, dir.path, '002', 85);
    expect(n2.length, 3);
    final volta = decodificar(File('${dir.path}/002_1.jpg').readAsBytesSync());
    expect(volta.w, 300);
    expect(volta.h, 3000);
    expect((volta.px[0] - 200).abs(), lessThan(4));
    dir.deleteSync(recursive: true);
  }, skip: _semOpencv);

  test('OpenCV: inpaint TELEA preenche o buraco com a cor em volta', () {
    final rec = Img.vazia(40, 40)..px.fillRange(0, 40 * 40 * 3, 180);
    final m = Mascara(40, 40);
    for (var y = 15; y < 25; y++) {
      for (var x = 15; x < 25; x++) {
        rec.px[(y * 40 + x) * 3] = 0;
        m.set(x, y);
      }
    }
    // o padrão do app (definido no isolate) é o OpenCV; aqui chama direto
    reconstruir(rec, 0, 0, m, (r, mk) => inpaintSimples(r, mk));
    expect((rec.px[(20 * 40 + 20) * 3] - 180).abs(), lessThan(10));
  });
}
