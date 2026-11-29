// Fase 4: importar .pdf, .epub, .tar, .cbt, .tar.gz/.tgz, .tar.bz2, .tar.xz;
// .rar/.7z e PDF sem imagem dão mensagem clara. Arquivos gerados aqui.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/dados/ccitt.dart';
import 'package:tradutor_manga/dados/pdf.dart';
import 'package:tradutor_manga/nucleo/motor.dart';

import 'fakes.dart';

/// JPEG mínimo (só os marcadores que [dimensoes] lê) com tamanho [w]x[h].
Uint8List jpeg(int w, int h) => Uint8List.fromList(
    [0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, h >> 8, h & 255, w >> 8, w & 255, 3, ...List.filled(20, 0), 0xFF, 0xD9]);

/// PDF montado à mão: [objetos] = número -> (dicionário, stream opcional).
Uint8List montarPdf(Map<int, (String, List<int>?)> objetos, int raiz) {
  final b = BytesBuilder()..add(latin1.encode('%PDF-1.5\n%\xE2\xE3\xCF\xD3\n'));
  for (final e in objetos.entries) {
    final (dic, stream) = e.value;
    b.add(latin1.encode('${e.key} 0 obj\n'));
    if (stream == null) {
      b.add(latin1.encode('$dic\nendobj\n'));
    } else {
      b.add(latin1.encode('${dic.replaceFirst('>>', '/Length ${stream.length} >>')}\nstream\n'));
      b.add(stream);
      b.add(latin1.encode('\nendstream\nendobj\n'));
    }
  }
  b.add(latin1.encode('trailer\n<< /Root $raiz 0 R /Size ${objetos.length + 1} >>\n%%EOF\n'));
  return b.toBytes();
}

/// Página que desenha a imagem [img] (objeto).
String pagina(int img) => '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] '
    '/Resources << /XObject << /Im0 $img 0 R >> >> /Contents 99 0 R >>';

void main() {
  late Directory dir;
  late Biblioteca bib;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('formatos_');
    bib = Biblioteca(Directory('${dir.path}/bib'));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<Capitulo?> importar(String nome, List<int> bytes, {bool caminho = true}) {
    final f = File('${dir.path}/$nome')..writeAsBytesSync(bytes);
    return bib.importar('cap', [Entrada(nome, () async => Uint8List.fromList(bytes), caminho ? f.path : null)], const Config());
  }

  List<List<int>> dims(Capitulo c) => [for (final k in c.chaves) c.dims[k]!];

  group('PDF', () {
    test('JPEG por página, na ordem da árvore de páginas (não dos objetos)', () async {
      final pdf = montarPdf({
        1: ('<< /Type /Catalog /Pages 2 0 R >>', null),
        2: ('<< /Type /Pages /Kids [4 0 R 3 0 R] /Count 2 >>', null),
        3: (pagina(5), null),
        4: (pagina(6), null),
        5: ('<< /Type /XObject /Subtype /Image /Width 200 /Height 300 /BitsPerComponent 8 /ColorSpace /DeviceRGB /Filter /DCTDecode >>', jpeg(200, 300)),
        6: ('<< /Type /XObject /Subtype /Image /Width 111 /Height 222 /BitsPerComponent 8 /ColorSpace /DeviceRGB /Filter [/DCTDecode] >>', jpeg(111, 222)),
        99: ('<< >>', latin1.encode('q 100 0 0 100 0 0 cm /Im0 Do Q')),
      }, 1);
      final c = (await importar('cap.pdf', pdf))!;
      expect(dims(c), [
        [111, 222],
        [200, 300]
      ]);
    });

    test('imagem comprimida (Flate, cinza/RGB, com e sem preditor PNG) vira PNG válido', () {
      final rgb = Uint8List.fromList([for (var i = 0; i < 4 * 3 * 3; i++) i * 7 % 256]);
      final semPred = zlib.encode(rgb);
      final linhas = <int>[for (var y = 0; y < 3; y++) ...[0, ...List.generate(4, (x) => x * 60 + y)]];
      final comPred = zlib.encode(linhas);
      final pdf = montarPdf({
        1: ('<< /Type /Catalog /Pages 2 0 R >>', null),
        2: ('<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>', null),
        3: (pagina(5), null),
        4: (pagina(6), null),
        5: ('<< /Subtype /Image /Width 4 /Height 3 /BitsPerComponent 8 /ColorSpace /DeviceRGB /Filter /FlateDecode >>', semPred),
        6: ('<< /Subtype /Image /Width 4 /Height 3 /BitsPerComponent 8 /ColorSpace /DeviceGray /Filter /FlateDecode '
            '/DecodeParms << /Predictor 15 /Colors 1 /Columns 4 >> >>', comPred),
      }, 1);
      final imgs = imagensDoPdf(pdf);
      expect(imgs, hasLength(2));
      for (final (i, png) in imgs.indexed) {
        expect(dimensoes(png), (4, 3));
        expect(png[25], i == 0 ? 2 : 0); // tipo de cor: RGB / cinza
        // IDAT = linhas com o byte de filtro
        final idat = _bloco(png, 'IDAT');
        expect(zlib.decode(idat).length, 3 * (1 + 4 * (i == 0 ? 3 : 1)));
        expect(_crcOk(png), isTrue);
      }
      expect(zlib.decode(_bloco(imgs[0], 'IDAT')).sublist(1, 13), rgb.sublist(0, 12));
    });

    test('páginas guardadas num stream de objetos (PDF 1.5) e recursos herdados', () {
      final paginas = '<< /Type /Page /Parent 2 0 R >> << /Type /Page /Parent 2 0 R >>';
      final cab = '3 0 4 ${paginas.indexOf('<<', 3)} ';
      final objstm = zlib.encode(latin1.encode(cab + paginas));
      final pdf = montarPdf({
        1: ('<< /Type /Catalog /Pages 2 0 R >>', null),
        2: ('<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /Resources << /XObject << /X 5 0 R >> >> >>', null),
        5: ('<< /Subtype /Image /Width 50 /Height 70 /BitsPerComponent 8 /Filter /DCTDecode >>', jpeg(50, 70)),
        7: ('<< /Type /ObjStm /N 2 /First ${cab.length} /Filter /FlateDecode >>', objstm),
      }, 1);
      expect(imagensDoPdf(pdf).map(dimensoes), [(50, 70), (50, 70)]);
    });

    test('PDF só de texto: mensagem clara (nada é criado)', () async {
      final pdf = montarPdf({
        1: ('<< /Type /Catalog /Pages 2 0 R >>', null),
        2: ('<< /Type /Pages /Kids [3 0 R] /Count 1 >>', null),
        3: ('<< /Type /Page /Parent 2 0 R /Resources << /Font << /F1 8 0 R >> >> /Contents 99 0 R >>', null),
        99: ('<< >>', latin1.encode('BT /F1 12 Tf (Ola) Tj ET')),
      }, 1);
      await expectLater(importar('texto.pdf', pdf),
          throwsA(isA<FormatoNaoSuportado>().having((e) => e.mensagem, 'mensagem', contains('não tem páginas em imagem'))));
      expect(bib.capitulos(), isEmpty);
    });

    test('fax CCITT Grupo 4 (escaneado em P&B): pixel a pixel igual à libtiff', () {
      // stream real do Pillow/libtiff (imagem 40x12: retângulo, linha, elipse)
      final g4 = _hex('26a182e0a21976703cd30cba23991c2f0ec8e13a08eec8e27c32f7d91cd7b239a29fda0cb9710cbb886161c00400');
      const ref = [
        '1111111111111110011111111111111111111111', '1111111111111111100111100000111111111111',
        '1110000000011111111001011111011111111111', '1110000000011111111110011111101111111111',
        '1110000000011111111101100111110111111111', '1110000000011111111101111001110111111111',
        '1110000000011111111110111110001111111111', '1110000000011111111111011111010011111111',
        '1110000000011111111111100000111100111111', '1110000000011111111111111111111111001111',
        '1111111111111111111111111111111111110011', '1111111111111111111111111111111111111100',
      ];
      final pdf = montarPdf({
        1: ('<< /Type /Catalog /Pages 2 0 R >>', null),
        2: ('<< /Type /Pages /Kids [3 0 R] /Count 1 >>', null),
        3: (pagina(5), null),
        5: ('<< /Subtype /Image /Width 40 /Height 12 /Filter [ /CCITTFaxDecode ] /DecodeParms [ << /K -1 /BlackIs1 true '
            '/Columns 40 /Rows 12 >> ] /BitsPerComponent 1 /ColorSpace /DeviceGray >>', g4),
      }, 1);
      final png = imagensDoPdf(pdf).single;
      expect(dimensoes(png), (40, 12));
      expect(png[24], 1); // 1 bit por pixel
      final linhas = zlib.decode(_bloco(png, 'IDAT'));
      final lido = [
        for (var y = 0; y < 12; y++)
          [for (var x = 0; x < 40; x++) (linhas[y * 6 + 1 + (x >> 3)] >> (7 - (x & 7))) & 1].join()
      ];
      expect(lido, ref);
    });

    test('PDFs reais: sem compressão (mutool convert) e paleta em hexadecimal (Pillow)', () {
      final pdf = montarPdf({
        1: ('<< /Type /Catalog /Pages 2 0 R >>', null),
        2: ('<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>', null),
        3: (pagina(5), null),
        4: (pagina(6), null),
        5: ('<< /Subtype /Image /Width 2 /Height 2 /BitsPerComponent 8 /ColorSpace /DeviceGray /DecodeParms << >> >>',
            [10, 20, 30, 40]),
        6: ('<< /Subtype /Image /Width 2 /Height 1 /BitsPerComponent 8 '
            '/ColorSpace [/Indexed /DeviceRGB 1 <FF000000FF00>] /Filter /ASCIIHexDecode >>', latin1.encode('0001>')),
      }, 1);
      final imgs = imagensDoPdf(pdf);
      expect(imgs.map(dimensoes), [(2, 2), (2, 1)]);
      expect(zlib.decode(_bloco(imgs[0], 'IDAT')), [0, 10, 20, 0, 30, 40]);
      expect(imgs[1][25], 3); // PNG com paleta
      expect(_bloco(imgs[1], 'PLTE'), [255, 0, 0, 0, 255, 0]);
      expect(zlib.decode(_bloco(imgs[1], 'IDAT')), [0, 0, 1]);
    });

    test('fax CCITT Grupo 3 1D (K = 0), montado bit a bit', () {
      // linha 1: 3 brancos (1000), 2 pretos (11), 3 brancos (1000); linha 2: 8 brancos (10011)
      final bits = '1000' '11' '1000' '10011';
      final bytes = Uint8List((bits.length + 7) ~/ 8);
      for (var i = 0; i < bits.length; i++) {
        if (bits[i] == '1') bytes[i >> 3] |= 0x80 >> (i & 7);
      }
      final out = decodificarCcitt(bytes, colunas: 8, linhas: 2);
      expect(out, [0xE7, 0xFF]); // 111 00 111 / 11111111 (preto = 0)
    });

    test('arquivo que não é PDF não trava', () {
      expect(() => imagensDoPdf(Uint8List.fromList(latin1.encode('<html>'))), throwsFormatException);
    });
  });

  group('compactados', () {
    Archive arquivo(List<(String, List<int>)> itens) {
      final a = Archive();
      for (final (nome, bytes) in itens) {
        a.add(ArchiveFile.bytes(nome, Uint8List.fromList(bytes)));
      }
      return a;
    }

    final paginas = [('pag 10.png', png(10, 10)), ('pag 2.png', png(2, 2)), ('pag 1.png', png(1, 1))];
    final esperado = [
      [1, 1],
      [2, 2],
      [10, 10]
    ];

    test('.tar e .cbt (ordem natural dos nomes)', () async {
      final tar = TarEncoder().encodeBytes(arquivo(paginas));
      expect(dims((await importar('cap.tar', tar))!), esperado);
      expect(dims((await importar('cap.cbt', tar, caminho: false))!), esperado);
    });

    test('.tar.gz, .tgz, .tar.bz2, .tar.xz (em fluxo e da memória); temporário apagado', () async {
      final tar = TarEncoder().encodeBytes(arquivo(paginas));
      final casos = {
        'a.tar.gz': GZipEncoder().encodeBytes(tar),
        'b.tgz': GZipEncoder().encodeBytes(tar),
        'c.tar.bz2': BZip2Encoder().encodeBytes(tar),
        'd.tar.xz': XZEncoder().encodeBytes(tar),
      };
      for (final e in casos.entries) {
        expect(dims((await importar(e.key, e.value))!), esperado, reason: e.key);
        expect(dims((await importar(e.key, e.value, caminho: false))!), esperado, reason: '${e.key} (memória)');
      }
      expect(Directory('${dir.path}/bib').listSync().where((f) => f.path.contains('.importando_')), isEmpty);
    });

    test('.epub: as imagens de dentro (sem o resto do livro)', () async {
      final epub = ZipEncoder().encodeBytes(arquivo([
        ('mimetype', latin1.encode('application/epub+zip')),
        ('OEBPS/content.opf', latin1.encode('<package/>')),
        ('OEBPS/images/p002.jpg', jpeg(20, 30)),
        ('OEBPS/images/p001.jpg', jpeg(10, 30)),
        ('OEBPS/text/p001.xhtml', latin1.encode('<html/>')),
      ]));
      expect(dims((await importar('livro.epub', epub))!), [
        [10, 30],
        [20, 30]
      ]);
    });

    test('compactado corrompido: mensagem em vez de travar', () async {
      await expectLater(importar('ruim.tar.gz', [1, 2, 3, 4, 5]), throwsA(isA<FormatoNaoSuportado>()));
    });
  });

  group('sem suporte', () {
    test('.rar/.cbr/.7z/.cb7 sozinhos: mensagem pedindo .zip/.cbz', () async {
      for (final ext in ['rar', 'cbr', '7z', 'cb7']) {
        await expectLater(importar('cap.$ext', [1, 2, 3]),
            throwsA(isA<FormatoNaoSuportado>().having((e) => e.mensagem, 'mensagem', contains('converta para .zip'))));
      }
    });

    test('junto com imagens: o capítulo é criado e avisa o que ficou de fora', () async {
      final f = File('${dir.path}/extra.rar')..writeAsBytesSync([1, 2]);
      final c = (await bib.importar('cap', [
        Entrada('1.png', () async => png(5, 5)),
        Entrada('extra.rar', () async => Uint8List(2), f.path),
      ], const Config()))!;
      expect(c.paginas, hasLength(1));
      expect(c.alerta, contains('extra.rar'));
    });

    test('extensaoArquivo reconhece as duplas', () {
      expect(extensaoArquivo('Cap 1.TAR.GZ'), '.tar.gz');
      expect(extensaoArquivo('a.tar.bz2'), '.tar.bz2');
      expect(extensaoArquivo('a.tgz'), '.tgz');
      expect(extensaoArquivo('foto.png'), '.png');
    });
  });
}

Uint8List _bloco(Uint8List png, String tipo) {
  final bd = ByteData.sublistView(png);
  for (var i = 8; i + 8 <= png.length;) {
    final n = bd.getUint32(i);
    if (latin1.decode(png.sublist(i + 4, i + 8)) == tipo) return png.sublist(i + 8, i + 8 + n);
    i += 12 + n;
  }
  throw StateError('sem $tipo');
}

bool _crcOk(Uint8List png) {
  final bd = ByteData.sublistView(png);
  for (var i = 8; i + 8 <= png.length;) {
    final n = bd.getUint32(i);
    if (getCrc32(png.sublist(i + 4, i + 8 + n)) != bd.getUint32(i + 8 + n)) return false;
    i += 12 + n;
  }
  return true;
}

Uint8List _hex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
