// Fase 3 na tela: segurar o dedo -> seleção -> apagar/mover/favoritar;
// pastas (criar, entrar, caminho); lixeira (restaurar).
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/ui/compartilhar.dart';
import 'package:tradutor_manga/ui/inicio.dart';

import 'fakes.dart';

void main() {
  late AmbienteFalso amb;
  late Processador proc;
  setUp(() async {
    amb = AmbienteFalso();
    proc = Processador(amb);
    await proc.iniciar();
    for (final n in ['Cap A', 'Cap B']) {
      final c = (await proc.bib.importar(n, [Entrada('1.png', () async => png(800, 1200))], const Config()))!;
      c.status = 'pronto';
      c.salvar();
    }
  });
  tearDown(() => amb.apagar());

  Future<void> abrir(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(home: Inicio(proc: proc)));
    await t.pumpAndSettle();
  }

  Finder cap(String n) => find.byKey(ValueKey('cap-$n'));

  testWidgets('segurar o dedo seleciona; apagar manda para a lixeira (com confirmação)', (t) async {
    await abrir(t);
    await t.longPress(cap('Cap A'));
    await t.pumpAndSettle();
    expect(find.text('1 selecionado'), findsOneWidget);
    await t.tap(cap('Cap B')); // na seleção, tocar soma em vez de abrir
    await t.pumpAndSettle();
    expect(find.text('2 selecionados'), findsOneWidget);
    await t.tap(find.byTooltip('Apagar'));
    await t.pumpAndSettle();
    expect(find.textContaining('vão para a lixeira'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Apagar'));
    await t.pumpAndSettle();
    expect(cap('Cap A'), findsNothing);
    expect(cap('Cap B'), findsNothing);
    expect(proc.bib.indice.lixeira.toSet(), {'Cap A', 'Cap B'});
    expect(find.text('Biblioteca'), findsOneWidget); // saiu do modo seleção

    // lixeira: restaurar
    await t.tap(find.byTooltip('Mais'));
    await t.pumpAndSettle();
    await t.tap(find.text('Lixeira'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byKey(const ValueKey('lixo-Cap A')), matching: find.byTooltip('Restaurar')));
    await t.pumpAndSettle();
    expect(proc.bib.indice.naLixeira('Cap A'), isFalse);
  });

  testWidgets('nova pasta, mover para ela e entrar (caminho no topo)', (t) async {
    await abrir(t);
    await t.tap(find.byTooltip('Mais'));
    await t.pumpAndSettle();
    await t.tap(find.text('Nova pasta'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('nome-pasta')), 'Solo Leveling');
    await t.tap(find.text('Criar'));
    await t.pumpAndSettle();
    final pasta = proc.bib.indice.pastas.values.single;
    expect(find.byKey(ValueKey('pasta-${pasta.id}')), findsOneWidget);

    await t.longPress(cap('Cap A'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Mover'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(SimpleDialog), matching: find.text('Solo Leveling')));
    await t.pumpAndSettle();
    expect(cap('Cap A'), findsNothing); // saiu da raiz
    expect(find.text('1 capítulo'), findsOneWidget);

    await t.tap(find.byKey(ValueKey('pasta-${pasta.id}')));
    await t.pumpAndSettle();
    expect(cap('Cap A'), findsOneWidget);
    expect(find.text('Biblioteca › Solo Leveling'), findsOneWidget);
  });

  testWidgets('pasta não pode ir para dentro de si mesma (nem aparece como destino)', (t) async {
    final a = proc.bib.indice.criarPasta('A');
    proc.bib.indice.criarPasta('B', paiId: a.id);
    await abrir(t);
    await t.longPress(find.byKey(ValueKey('pasta-${a.id}')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Mover'));
    await t.pumpAndSettle();
    final dialogo = find.byType(SimpleDialog);
    expect(find.descendant(of: dialogo, matching: find.text('A')), findsNothing);
    expect(find.descendant(of: dialogo, matching: find.text('B')), findsNothing);
    expect(find.descendant(of: dialogo, matching: find.text('Biblioteca (início)')), findsOneWidget);
  });

  testWidgets('favoritar pela seleção e filtrar só favoritos', (t) async {
    await abrir(t);
    await t.longPress(cap('Cap B'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Favoritar'));
    await t.pumpAndSettle();
    expect(proc.bib.indice.favorito('Cap B'), isTrue);
    await t.tap(find.byTooltip('Cancelar seleção'));
    await t.pumpAndSettle();
    // aba Favoritos
    await t.pumpWidget(MaterialApp(home: Inicio(proc: proc, somenteFavoritos: true)));
    await t.pumpAndSettle();
    expect(cap('Cap B'), findsOneWidget);
    expect(cap('Cap A'), findsNothing);
  });

  testWidgets('busca acha capítulos de qualquer pasta', (t) async {
    final a = proc.bib.indice.criarPasta('A');
    proc.bib.indice.mover(capitulos: ['Cap B'], destino: a.id);
    await abrir(t);
    expect(cap('Cap B'), findsNothing);
    await t.tap(find.byTooltip('Buscar'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('busca')), 'cap b');
    await t.pumpAndSettle();
    expect(cap('Cap B'), findsOneWidget);
    expect(cap('Cap A'), findsNothing);
  });

  testWidgets('compartilhar oferece link, pacote e só traduzidas; receber explica link errado', (t) async {
    await abrir(t);
    await t.longPress(cap('Cap A'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Compartilhar'));
    await t.pumpAndSettle();
    expect(find.text('Link na Wi-Fi'), findsOneWidget);
    expect(find.text('Arquivo do app'), findsOneWidget);
    expect(find.text('Só as páginas traduzidas'), findsOneWidget);

    await t.pumpWidget(const SizedBox()); // fecha a folha aberta
    await t.pumpWidget(MaterialApp(home: TelaReceber(proc: proc)));
    await t.enterText(find.byKey(const ValueKey('campo-link')), 'oi tudo bem');
    await t.tap(find.text('Buscar'));
    await t.pumpAndSettle();
    expect(find.textContaining('Cole o link'), findsOneWidget);
  });
}
