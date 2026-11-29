// Fase 3: pastas aninhadas, mover, favoritos, lixeira (30 dias), migração e
// a esteira respeitando a lixeira.
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/dados/indice.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';

import 'fakes.dart';

void main() {
  late Directory dir;
  var agora = DateTime(2026, 11, 29);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('indice_');
    agora = DateTime(2026, 11, 29);
  });
  tearDown(() => dir.deleteSync(recursive: true));
  Indice abrir() => Indice(File('${dir.path}/biblioteca.json'), agora: () => agora);

  group('Indice', () {
    test('pastas aninhadas, caminho e recarga do arquivo', () {
      final i = abrir();
      final a = i.criarPasta('  Solo   Leveling ');
      final b = i.criarPasta('Temporada 2', paiId: a.id);
      i.mover(capitulos: ['cap 1'], destino: b.id);
      i.favoritar(['cap 1'], true);
      final j = abrir();
      expect(j.pastas[a.id]!.nome, 'Solo Leveling');
      expect([for (final p in j.caminho(b.id)) p.nome], ['Solo Leveling', 'Temporada 2']);
      expect(j.subpastas(null).map((p) => p.id), [a.id]);
      expect(j.pastaDe('cap 1'), b.id);
      expect(j.favorito('cap 1'), isTrue);
      expect(j.capitulosEm(a.id), ['cap 1']); // em qualquer nível
    });

    test('mover pasta para dentro de si mesma (ou de uma subpasta) é bloqueado', () {
      final i = abrir();
      final a = i.criarPasta('A'), b = i.criarPasta('B', paiId: a.id), c = i.criarPasta('C', paiId: b.id);
      expect(() => i.mover(pastasIds: [a.id], destino: a.id), throwsStateError);
      expect(() => i.mover(pastasIds: [a.id], destino: c.id), throwsStateError);
      expect(i.pastas[a.id]!.paiId, isNull); // nada mudou
      i.mover(pastasIds: [c.id]); // para a raiz: pode
      expect(i.pastas[c.id]!.paiId, isNull);
    });

    test('lixeira: some da pasta, volta para onde estava, vence em 30 dias', () {
      final i = abrir();
      final a = i.criarPasta('A');
      i.mover(capitulos: ['x', 'y'], destino: a.id);
      i.paraLixeira(capitulos: ['x']);
      expect(i.naLixeira('x'), isTrue);
      expect(i.capitulosEm(a.id), ['y']);
      agora = agora.add(const Duration(days: 29));
      expect(i.vencidos(), isEmpty);
      agora = agora.add(const Duration(days: 1));
      expect(i.vencidos(), ['x']);
      i.restaurar(['x']);
      expect(i.naLixeira('x'), isFalse);
      expect(i.pastaDe('x'), a.id);
    });

    test('apagar pasta: capítulos de dentro (todos os níveis) vão para a lixeira e voltam para a raiz', () {
      final i = abrir();
      final a = i.criarPasta('A'), b = i.criarPasta('B', paiId: a.id);
      i.mover(capitulos: ['x'], destino: a.id);
      i.mover(capitulos: ['y'], destino: b.id);
      i.paraLixeira(pastasIds: [a.id]);
      expect(i.pastas, isEmpty);
      expect(i.lixeira.toSet(), {'x', 'y'});
      i.restaurar(['y']);
      expect(i.pastaDe('y'), isNull);
    });

    test('arquivo corrompido ou com pai inexistente/ciclo: não trava, vai para a raiz', () {
      File('${dir.path}/biblioteca.json').writeAsStringSync('{lixo');
      expect(abrir().pastas, isEmpty);
      File('${dir.path}/biblioteca.json').writeAsStringSync(
          '{"pastas": {"a": {"nome": "A", "pai": "b"}, "b": {"nome": "B", "pai": "a"}, "c": {"nome": "C", "pai": "z"}},'
          '"capitulos": {"x": {"pasta": "z"}}}');
      final i = abrir();
      expect(i.pastas.values.where((p) => p.paiId == null).length, greaterThanOrEqualTo(2));
      expect(i.pastas['c']!.paiId, isNull);
      expect(i.pastaDe('x'), isNull);
    });
  });

  group('Biblioteca e esteira', () {
    Future<(Processador, AmbienteFalso)> iniciar() async {
      final amb = AmbienteFalso();
      final p = Processador(amb);
      await p.iniciar();
      return (p, amb);
    }

    Future<Capitulo> importar(Processador p, String nome) async =>
        (await p.bib.importar(nome, [Entrada('1.png', () async => png(800, 1200))], const Config()))!;

    test('MIGRAÇÃO: capítulos de antes das pastas aparecem na raiz', () async {
      final (p, amb) = await iniciar();
      await importar(p, 'Antigo');
      File('${amb.raiz.path}/biblioteca/biblioteca.json').deleteSync(); // como na 1.4.x
      final p2 = Processador(amb);
      await p2.iniciar();
      expect(p2.bib.ordenados().map((c) => c.nome), ['Antigo']);
      amb.apagar();
    });

    test('lixeira para a tradução; restaurar retoma; esvaziar apaga do aparelho', () async {
      final (p, amb) = await iniciar();
      final cap = await importar(p, 'X');
      p.paraLixeira(capitulos: ['X']); // antes de traduzir
      p.enfileirar(cap); // nem se alguém pedir de novo… (enfileirar tira do cancelado)
      p.paraLixeira(capitulos: ['X']);
      await p.ocioso();
      expect(cap.paginas.values.toSet(), {'pendente'});
      expect(p.bib.ordenados(), isEmpty);
      p.restaurar(['X']);
      await p.ocioso();
      expect(cap.paginas.values.toSet(), {'ok'});
      expect(p.bib.ordenados().map((c) => c.nome), ['X']);
      p.paraLixeira(capitulos: ['X']);
      p.esvaziarLixeira();
      expect(cap.dir.existsSync(), isFalse);
      expect(p.bib.indice.caps.containsKey('X'), isFalse);
      amb.apagar();
    });

    test('ao abrir o app, o que está há 30 dias na lixeira é apagado de vez', () async {
      final (p, amb) = await iniciar();
      final cap = await importar(p, 'Velho');
      p.paraLixeira(capitulos: ['Velho']);
      p.bib.indice.caps['Velho']!.apagadoEm = DateTime.now().subtract(const Duration(days: 31)).millisecondsSinceEpoch / 1000;
      p.bib.indice.salvar();
      final p2 = Processador(amb);
      await p2.iniciar();
      expect(cap.dir.existsSync(), isFalse);
      amb.apagar();
    });

    test('.zip da pasta: subpastas e um .cbz por capítulo; capa = 1ª página do 1º capítulo', () async {
      final (p, amb) = await iniciar();
      await importar(p, 'Cap 1');
      await importar(p, 'Cap 2');
      final a = p.bib.indice.criarPasta('Série: A/B');
      final b = p.bib.indice.criarPasta('Volume 1', paiId: a.id);
      p.organizar((i) {
        i.mover(capitulos: ['Cap 1'], destino: a.id);
        i.mover(capitulos: ['Cap 2'], destino: b.id);
      });
      expect(p.bib.capaDaPasta(a), isNotNull);
      final zip = await p.exportarPasta(a.id);
      final nomes = [for (final f in ZipDecoder().decodeBytes(zip.readAsBytesSync()).files) f.name]..sort();
      expect(nomes, ['Série_ A_B/Cap 1.cbz', 'Série_ A_B/Volume 1/Cap 2.cbz']);
      // capa escolhida pelo usuário vence a automática
      p.bib.definirCapa(a, png(3, 3));
      expect(p.bib.capaDaPasta(a)!.path, endsWith('${a.id}.img'));
      amb.apagar();
    });

    test('leitor: anterior/próximo só dentro da mesma pasta', () async {
      final (p, amb) = await iniciar();
      for (final n in ['A1', 'A2', 'Raiz']) {
        await importar(p, n);
      }
      final a = p.bib.indice.criarPasta('A');
      p.organizar((i) => i.mover(capitulos: ['A1', 'A2'], destino: a.id));
      expect(p.bib.ordenados(pasta: a.id).map((c) => c.nome).toSet(), {'A1', 'A2'});
      expect(p.bib.ordenados().map((c) => c.nome), ['Raiz']);
      amb.apagar();
    });
  });
}
