import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';

import 'fakes.dart';

Uint8List jpeg(int w, int h) => Uint8List.fromList([
      0xFF, 0xD8, // SOI
      0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, // APP0 curto
      0xFF, 0xC0, 0x00, 0x0B, 0x08, h >> 8, h & 255, w >> 8, w & 255, 0x01, 0x01, 0x11, 0x00,
      0xFF, 0xD9,
    ]);

Uint8List gif(int w, int h) =>
    Uint8List.fromList([...'GIF89a'.codeUnits, w & 255, w >> 8, h & 255, h >> 8, 0, 0, 0]);

Uint8List bmp(int w, int h) {
  final b = ByteData(30);
  b.setUint8(0, 0x42);
  b.setUint8(1, 0x4D);
  b.setInt32(18, w, Endian.little);
  b.setInt32(22, -h, Endian.little); // altura negativa = de cima p/ baixo
  return b.buffer.asUint8List();
}

Uint8List webpVp8x(int w, int h) {
  final b = Uint8List(30);
  b.setAll(0, 'RIFF'.codeUnits);
  b.setAll(8, 'WEBPVP8X'.codeUnits);
  final w1 = w - 1, h1 = h - 1;
  b.setAll(24, [w1 & 255, (w1 >> 8) & 255, w1 >> 16, h1 & 255, (h1 >> 8) & 255, h1 >> 16]);
  return b;
}

void main() {
  late Directory dir;
  late Biblioteca bib;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('bib_');
    bib = Biblioteca(Directory('${dir.path}/b'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('dimensões pelo cabeçalho', () {
    expect(dimensoes(png(800, 1200)), (800, 1200));
    expect(dimensoes(jpeg(690, 3000)), (690, 3000));
    expect(dimensoes(gif(320, 240)), (320, 240));
    expect(dimensoes(bmp(64, 48)), (64, 48));
    expect(dimensoes(webpVp8x(1080, 20000)), (1080, 20000));
    expect(dimensoes(Uint8List.fromList('não é imagem'.codeUnits)), isNull);
  });

  test('ordem natural', () {
    final n = ['10.png', '2.png', 'cap1/1.png', '1.png']..sort(compararNatural);
    expect(n, ['1.png', '2.png', '10.png', 'cap1/1.png']);
  });

  test('importar: imagens soltas em ordem natural, depois o zip; lixo ignorado', () async {
    final zip = Archive()
      ..addFile(ArchiveFile.bytes('cap/2.jpg', jpeg(100, 200)))
      ..addFile(ArchiveFile.bytes('cap/10.jpg', jpeg(100, 210)))
      ..addFile(ArchiveFile.bytes('__MACOSX/cap/._2.jpg', jpeg(1, 1)))
      ..addFile(ArchiveFile.bytes('cap/leiame.txt', Uint8List(3)));
    final zipBytes = Uint8List.fromList(ZipEncoder().encodeBytes(zip));
    final zipFile = File('${dir.path}/cap.cbz')..writeAsBytesSync(zipBytes);
    final cap = await bib.importar('Meu Cap: 1!', [
      Entrada('10.png', () async => png(10, 10)),
      Entrada('2.png', () async => png(20, 20)),
      Entrada('quebrada 99.png', () async => Uint8List.fromList([1, 2, 3])),
      Entrada('cap.cbz', zipFile.readAsBytes, zipFile.path),
    ], const Config(origem: 'ja', destino: 'es'));
    expect(cap, isNotNull);
    expect(cap!.nome, 'Meu Cap 1'); // sem caracteres proibidos em nome de pasta
    expect(cap.chaves, ['001', '002', '003', '004']);
    expect([for (final k in cap.chaves) cap.dims[k]![1]], [20, 10, 200, 210]);
    expect(cap.paginas.values.toSet(), {'pendente'});
    expect(bib.ultimaConfig().destino, 'es');
    // nome repetido ganha sufixo
    final cap2 = await bib.importar('Meu Cap: 1!', [Entrada('1.png', () async => png(5, 5))], const Config());
    expect(cap2!.nome, 'Meu Cap 1 (2)');
  });

  test('importar só lixo: não cria capítulo vazio', () async {
    final cap = await bib.importar('x', [Entrada('a.png', () async => Uint8List(4))], const Config());
    expect(cap, isNull);
    expect(bib.capitulos(), isEmpty);
  });

  test('estado sobrevive a fechar e abrir; mesma instância compartilhada', () async {
    final cap = (await bib.importar('A', [Entrada('1.png', () async => png(5, 5))], const Config()))!;
    cap.paginas['001'] = 'ok';
    cap.tiles['001'] = 2;
    cap.salvarOcr('001', [Linha(1, 2, 30, 40, 'olá')]);
    cap.salvar();
    expect(identical(bib.capitulo('A'), cap), isTrue);
    final relido = Biblioteca(bib.raiz).capitulo('A')!;
    expect(relido.paginas['001'], 'ok');
    expect(relido.tiles['001'], 2);
    expect(relido.ocrSalvo('001')!.single.texto, 'olá');
  });

  test('REGRESSÃO: salvar OCR depois de apagar não recria a pasta', () async {
    final cap = (await bib.importar('A', [Entrada('1.png', () async => png(5, 5))], const Config()))!;
    bib.apagar(cap);
    cap.salvarOcr('001', [Linha(1, 2, 3, 4, 'x')]);
    cap.salvar();
    expect(cap.dir.existsSync(), isFalse);
    expect(bib.capitulos(), isEmpty);
  });

  test('exportar .cbz: traduzidas em ordem, original onde não há tradução', () async {
    final cap = (await bib.importar('A', [
      Entrada('1.png', () async => png(5, 5)),
      Entrada('2.png', () async => png(5, 5)),
    ], const Config()))!;
    File('${cap.dir.path}/001_0.jpg').writeAsBytesSync([1]);
    File('${cap.dir.path}/001_1.jpg').writeAsBytesSync([2]);
    cap.tiles['001'] = 2;
    final f = await bib.exportarCbz(cap, Directory('${dir.path}/tmp')..createSync());
    final arq = ZipDecoder().decodeBytes(f.readAsBytesSync());
    expect([for (final e in arq.files) e.name], ['0001.jpg', '0002.jpg', '0003.png']);
    expect(arq.files[0].readBytes(), [1]);
  });

  group('ordem dos capítulos', () {
    Future<Capitulo> cap(String nome, String arquivo) async {
      final c = (await bib.importar(nome, [Entrada(arquivo, () async => png(5, 5))], const Config()))!;
      await Future<void>.delayed(const Duration(milliseconds: 5)); // datas diferentes
      return c;
    }

    test('número do capítulo', () {
      expect(numeroCapitulo('Solo Leveling 12'), ('solo leveling', 12.0));
      expect(numeroCapitulo('solo_leveling_cap12.5.cbz'), ('solo leveling', 12.5));
      expect(numeroCapitulo('Chapter 136'), ('', 136.0));
      expect(numeroCapitulo('Especial'), isNull);
    });

    test('automática, nome do arquivo e data', () async {
      await cap('Cap 10', 'obra_010.png');
      await cap('Cap 2', 'obra_002.png');
      await cap('Extra', 'zzz.png');
      await cap('Cap 1', 'obra_001.png');
      List<String> nomes(String m) => [for (final c in ordenarCapitulos(bib.capitulos(), m)) c.nome];
      expect(nomes('auto'), ['Cap 1', 'Cap 2', 'Cap 10', 'Extra']);
      expect(nomes('nome'), ['Cap 1', 'Cap 2', 'Cap 10', 'Extra']);
      expect(nomes('data'), ['Cap 10', 'Cap 2', 'Extra', 'Cap 1']);
    });

    test('REGRESSÃO: o capítulo que termina por último não sobe na lista', () async {
      final a = await cap('Cap 1', 'c1.png');
      await cap('Cap 2', 'c2.png');
      a.paginas['001'] = 'ok'; // terminou de processar agora
      a.salvar();
      expect([for (final c in ordenarCapitulos(bib.capitulos(), 'data')) c.nome], ['Cap 1', 'Cap 2']);
    });

    test('origem = arquivo escolhido; escolha salva', () async {
      final c = await cap('X', 'meu_capitulo_7.png');
      expect(Biblioteca(bib.raiz).capitulo('X')!.origem, 'meu_capitulo_7.png');
      expect(c.origem, 'meu_capitulo_7.png');
      expect(bib.ordem, 'auto');
      bib.ordem = 'nome';
      expect(Biblioteca(bib.raiz).ordem, 'nome');
      expect(() => bib.ordem = 'xyz', throwsArgumentError);
    });
  });
}
