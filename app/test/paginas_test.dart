// Ordem das páginas de um capítulo enviado como imagens soltas.
// Fixture: nomes e horas de download REAIS de um capítulo (o site dá nomes
// aleatórios, UUID); a ordem certa é a do download (1º = página de título).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/arquivos.dart';

import 'fakes.dart';

/// (nome, hora do download em ms), na ordem alfabética em que o seletor lista.
const baixados = [
  ('1b665222-3c10-4ced-8985-eb590df7f3e0.png', 1795914593000),
  ('39b41ce1-3347-4e4f-97c6-3f682b13a72d.png', 1795914559000),
  ('41fd4334-0037-45a9-9050-3ab383855bde.png', 1795914640000),
  ('45acd3a0-c285-484a-82ac-92ad8ce60078.png', 1795914613000),
  ('6c6c2373-de70-406c-8ce0-006e3e7e111f.png', 1795914632000),
  ('6d315323-80ab-4fe5-8f26-7f8e6e60f7d8.png', 1795914628000),
  ('764f2db8-2427-4f26-86d9-bd61f2a3b4c0.png', 1795914606000),
  ('8446ad05-272f-45da-a545-f4d86f646509.png', 1795914579000),
  ('8632853e-1e0d-43c3-9e14-6b13e572510a.png', 1795914636000),
  ('8cddce46-e85f-4fcd-b835-dfaf520897c5.png', 1795914617000),
  ('ab302198-2546-4dcd-8e6b-20e83a2c10da.png', 1795914569000),
  ('c4b07d12-8ad9-44f6-bd2b-e507221cec08.png', 1795914620000),
  ('df36f453-3410-4200-8627-7ab30dc885aa.png', 1795914610000),
];

/// A ordem real das páginas (a do download).
const ordemCerta = [
  '39b41ce1-3347-4e4f-97c6-3f682b13a72d.png',
  'ab302198-2546-4dcd-8e6b-20e83a2c10da.png',
  '8446ad05-272f-45da-a545-f4d86f646509.png',
  '1b665222-3c10-4ced-8985-eb590df7f3e0.png',
  '764f2db8-2427-4f26-86d9-bd61f2a3b4c0.png',
  'df36f453-3410-4200-8627-7ab30dc885aa.png',
  '45acd3a0-c285-484a-82ac-92ad8ce60078.png',
  '8cddce46-e85f-4fcd-b835-dfaf520897c5.png',
  'c4b07d12-8ad9-44f6-bd2b-e507221cec08.png',
  '6d315323-80ab-4fe5-8f26-7f8e6e60f7d8.png',
  '6c6c2373-de70-406c-8ce0-006e3e7e111f.png',
  '8632853e-1e0d-43c3-9e14-6b13e572510a.png',
  '41fd4334-0037-45a9-9050-3ab383855bde.png',
];

void main() {
  test('nome aleatório (UUID) não serve para ordenar; nome numerado serve', () {
    expect(nomesTemOrdem([for (final b in baixados) b.$1]), isFalse);
    expect(nomesTemOrdem(['001.png', '002.png', '010.png']), isTrue);
    expect(nomesTemOrdem(['image (1).jpg', 'image (2).jpg', 'image (10).jpg']), isTrue);
    expect(nomesTemOrdem(['capa.jpg', 'fim.jpg']), isFalse);
    expect(nomesTemOrdem(['p1.jpg', 'p1 (1).jpg']), isFalse); // número repetido
  });

  test('REGRESSÃO: automática põe o capítulo real na ordem do download', () {
    final arqs = [for (final (i, b) in baixados.indexed) InfoArquivo(b.$1, b.$2, i)];
    final (r, usado) = ordenarPaginas(arqs, 'auto');
    expect(usado, 'data');
    expect([for (final a in r) a.nome], ordemCerta);
    // o critério antigo (nome) embaralhava: a página de título não era a 1ª
    final (porNome, _) = ordenarPaginas(arqs, 'nome');
    expect(porNome.first.nome, isNot(ordemCerta.first));
  });

  test('automática: nome numerado vence a data; sem data nem número, a seleção', () {
    final numerados = [
      const InfoArquivo('pag 2.jpg', 100, 0),
      const InfoArquivo('pag 10.jpg', 50, 1),
      const InfoArquivo('pag 1.jpg', 300, 2),
    ];
    expect([for (final a in ordenarPaginas(numerados, 'auto').$1) a.nome], ['pag 1.jpg', 'pag 2.jpg', 'pag 10.jpg']);
    final semNada = [const InfoArquivo('b8f2c1d4e5f6a7b8.png', null, 1), const InfoArquivo('a1c2e3f4a5b6c7d8.png', null, 0)];
    final (r, usado) = ordenarPaginas(semNada, 'auto');
    expect(usado, 'selecao');
    expect(r.first.selecao, 0);
  });

  test('critérios explícitos', () {
    final arqs = [const InfoArquivo('b.jpg', 1, 2), const InfoArquivo('a.jpg', 3, 0), const InfoArquivo('c.jpg', 2, 1)];
    List<String> nomes(String m) => [for (final a in ordenarPaginas(arqs, m).$1) a.nome];
    expect(nomes('nome'), ['a.jpg', 'b.jpg', 'c.jpg']);
    expect(nomes('data'), ['b.jpg', 'c.jpg', 'a.jpg']);
    expect(nomes('selecao'), ['a.jpg', 'c.jpg', 'b.jpg']);
  });

  group('importar e reordenar', () {
    late Directory dir;
    late Biblioteca bib;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('pag_');
      bib = Biblioteca(Directory('${dir.path}/b'));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    /// Cada página com largura = posição na ordem certa (dá para conferir pelo conteúdo).
    List<Entrada> entradas() => [
          for (final b in baixados)
            Entrada(b.$1, () async => png(ordemCerta.indexOf(b.$1) + 1, 50), null, b.$2),
        ];
    List<int> larguras(Capitulo c) => [for (final k in c.chaves) dimensoes(c.orig(k).readAsBytesSync())!.$1];

    test('REGRESSÃO: importar imagens com nome aleatório fica na ordem do download', () async {
      final c = (await bib.importar('Cap', entradas(), const Config()))!;
      expect(c.ordemPaginas, 'data');
      expect(larguras(c), List.generate(13, (i) => i + 1));
      expect(c.arquivos['001']!.nome, ordemCerta.first);
      expect(Capitulo(c.dir).arquivos['013']!.nome, ordemCerta.last); // salvo em disco
    });

    test('reordenar depois move original, OCR e traduzidas juntos', () async {
      final c = (await bib.importar('Cap', entradas(), const Config(), ordemPaginas: 'nome'))!;
      expect(larguras(c), isNot(List.generate(13, (i) => i + 1)));
      for (final k in c.chaves) {
        c.salvarOcr(k, [Linha(0, 0, 10, 10, 'texto da ${c.arquivos[k]!.nome}')]);
        File('${c.dir.path}/${k}_0.jpg').writeAsStringSync('traduzida de ${c.arquivos[k]!.nome}');
        c.tiles[k] = 1;
        c.paginas[k] = 'ok';
      }
      final versoes = Map.of(c.versao);
      expect(bib.reordenarPaginas(c, 'auto'), 'data');
      expect(larguras(c), List.generate(13, (i) => i + 1));
      for (final k in c.chaves) {
        final nome = c.arquivos[k]!.nome;
        expect(c.ocrSalvo(k)!.single.texto, 'texto da $nome');
        expect(File('${c.dir.path}/${k}_0.jpg').readAsStringSync(), 'traduzida de $nome');
        expect(c.versao[k]!, greaterThan(versoes[k] ?? 0)); // o leitor recarrega a imagem
      }
      expect(c.dir.listSync(recursive: true).where((f) => f.path.endsWith('.reordenando')), isEmpty);
      expect(Capitulo(c.dir).ordemPaginas, 'data');
    });

    test('o que o seletor do Android devolve vira capítulo na ordem do download', () async {
      // formato do canal tradutor/arquivos: na ordem da seleção, com cópia no cache
      final itens = [
        for (final (i, b) in baixados.indexed)
          {
            'nome': b.$1,
            'caminho': (File('${dir.path}/importar/${i}_${b.$1}')
                  ..createSync(recursive: true)
                  ..writeAsBytesSync(png(ordemCerta.indexOf(b.$1) + 1, 50)))
                .path,
            'data': b.$2,
            'selecao': i,
          }
      ];
      final entradas = [for (final m in itens) entradaDoSeletor(m)];
      final c = (await bib.importar('Cap', entradas, const Config()))!;
      expect(larguras(c), List.generate(13, (i) => i + 1));
      expect(entradas.first.data, baixados.first.$2);
    });

    test('capítulo antigo (sem os dados dos arquivos) explica o que fazer', () async {
      final c = (await bib.importar('Cap', entradas(), const Config()))!;
      c.arquivos.clear();
      expect(() => bib.reordenarPaginas(c, 'data'), throwsA(isA<StateError>()));
    });
  });
}
