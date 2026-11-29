// Fase 5: perfil, registro de atividade e números por faixa (relógio falso).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/dados/perfil.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/ui/perfil.dart';

import 'fakes.dart';

void main() {
  late Directory dir;
  var agora = DateTime(2026, 11, 29, 12);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('perfil_');
    agora = DateTime(2026, 11, 29, 12);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('Eventos', () {
    Eventos abrir() => Eventos(File('${dir.path}/eventos.jsonl'), agora: () => agora);

    test('limites das faixas: 1, 7, 30, 365 dias e desde o início', () {
      final e = abrir();
      // um "lido" em cada idade (em dias), com páginas = idade + 1
      for (final idade in [0, 1, 6, 7, 29, 30, 364, 365, 800]) {
        agora = DateTime(2026, 11, 29, 12).subtract(Duration(days: idade, minutes: idade == 0 ? 0 : 1));
        e.registrar('lido', 'cap $idade', paginas: idade + 1);
      }
      agora = DateTime(2026, 11, 29, 12);
      int lidos(int? dias) => e.resumo(dias).lidos;
      expect(lidos(1), 1); // só o de agora (o de 1 dia e 1 min já passou)
      expect(lidos(7), 3); // 0, 1, 6
      expect(lidos(30), 5); // + 7, 29
      expect(lidos(365), 7); // + 30, 364
      expect(lidos(null), 9);
      expect(e.resumo(7).paginasLidas, 1 + 2 + 7);
    });

    test('registro só de acréscimo: sobrevive a reabrir; linha cortada é ignorada', () {
      abrir()
        ..registrar('traduzido', 'A', paginas: 20)
        ..registrar('favoritado', 'A');
      File('${dir.path}/eventos.jsonl').writeAsStringSync('{"t": "lido", "c": "B", "q": 1', mode: FileMode.append);
      final e = abrir();
      expect(e.todos, hasLength(2));
      final r = e.resumo(null);
      expect((r.traduzidos, r.paginasTraduzidas, r.favoritados), (1, 20, 1));
      expect(e.tem('traduzido', 'A'), isTrue);
    });
  });

  group('Perfil', () {
    test('nome, descrição e data de criação ficam gravados; foto troca de arquivo', () {
      final p = Perfil(dir, agora: () => agora);
      p.editar(nome: '  Ana ', descricao: 'leitor de manhwa');
      p.definirFoto(png(4, 4), 'GIF');
      final primeira = p.foto!;
      agora = agora.add(const Duration(days: 3));
      final q = Perfil(dir, agora: () => agora);
      expect((q.nome, q.descricao), ('Ana', 'leitor de manhwa'));
      expect(q.criado, DateTime(2026, 11, 29, 12)); // a data da 1ª vez, não a de hoje
      expect(q.foto!.path, endsWith('.gif'));
      q.definirFoto(png(5, 5), 'webp');
      expect(primeira.existsSync(), isFalse); // a antiga sai
      q.definirFoto(null, '');
      expect(Perfil(dir).foto, isNull);
    });
  });

  group('na esteira e no leitor', () {
    test('traduzido (uma vez), favoritado, compartilhado e lido com 90% das páginas', () async {
      final amb = AmbienteFalso();
      final p = Processador(amb);
      await p.iniciar();
      final cap = (await p.bib.importar(
          'X', [for (var i = 1; i <= 10; i++) Entrada('$i.png', () async => png(800, 1200))], const Config()))!;
      p.enfileirar(cap);
      await p.ocioso();
      p.refazer(cap, tudo: true);
      await p.ocioso();
      p.favoritar(['X'], true);
      p.favoritar(['X'], false); // desfavoritar não conta
      await p.exportar(cap);
      for (final k in cap.chaves.take(8)) {
        p.marcarVista(cap, k);
      }
      expect(p.eventos.resumo(null).lidos, 0); // 80%: ainda não
      p.marcarVista(cap, cap.chaves[8]);
      p.marcarVista(cap, cap.chaves[9]);
      final r = p.eventos.resumo(1);
      expect((r.traduzidos, r.paginasTraduzidas, r.favoritados, r.compartilhados, r.lidos, r.paginasLidas),
          (1, 10, 1, 1, 1, 10));
      amb.apagar();
    });
  });

  testWidgets('tela: números da faixa escolhida e editar o nome', (t) async {
    final amb = AmbienteFalso();
    late Processador p;
    await t.runAsync(() async {
      p = Processador(amb);
      await p.iniciar();
      amb.relogio = DateTime(2026, 11, 20, 12);
      p.eventos.registrar('lido', 'antigo', paginas: 30); // 9 dias atrás
      amb.relogio = DateTime(2026, 11, 29, 12);
      p.eventos.registrar('lido', 'novo', paginas: 12);
    });
    await t.pumpWidget(MaterialApp(home: TelaPerfil(proc: p)));
    await t.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('num-Capítulos lidos')), matching: find.text('1')), findsNothing);
    expect(find.byKey(const ValueKey('num-Capítulos lidos')), findsOneWidget);
    expect((t.widget(find.byKey(const ValueKey('num-Capítulos lidos'))) as Text).data, '1'); // 7 dias
    await t.tap(find.text('30 dias'));
    await t.pumpAndSettle();
    expect((t.widget(find.byKey(const ValueKey('num-Capítulos lidos'))) as Text).data, '2');
    expect((t.widget(find.byKey(const ValueKey('num-Páginas lidas'))) as Text).data, '42');

    await t.tap(find.byTooltip('Editar perfil'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('perfil-nome')), 'Leitor Teste');
    await t.tap(find.text('Salvar'));
    await t.pumpAndSettle();
    expect(find.text('Leitor Teste'), findsOneWidget);
    expect(p.perfil.nome, 'Leitor Teste');
    amb.apagar();
  });
}
