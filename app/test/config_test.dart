// Tela de configurações (REGRESSÃO do erro "idioma indisponível").
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/ui/config.dart';

import 'fakes.dart';

void main() {
  late AmbienteFalso amb;
  late Processador proc;
  setUp(() async {
    amb = AmbienteFalso();
    proc = Processador(amb);
    await proc.iniciar();
  });
  tearDown(() => amb.apagar());

  Future<void> abrir(WidgetTester t) async {
    await t.pumpWidget(MaterialApp(home: Configuracoes(modelos: amb.modelos, proc: proc)));
    await t.pumpAndSettle();
  }

  testWidgets('mostra o estado de cada idioma; inglês embutido sem "Remover"', (t) async {
    amb.modelos.baixados.add('ko');
    await abrir(t);
    expect(find.descendant(of: find.byKey(const ValueKey('idioma-ko')), matching: find.text('baixado')),
        findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('idioma-pt')), matching: find.text('Baixar')),
        findsOneWidget);
    final en = find.byKey(const ValueKey('idioma-en'));
    expect(find.descendant(of: en, matching: find.text('já vem no aplicativo')), findsOneWidget);
    expect(find.descendant(of: en, matching: find.byType(TextButton)), findsNothing);
  });

  testWidgets('baixar pelo botão', (t) async {
    await abrir(t);
    await t.ensureVisible(find.byKey(const ValueKey('idioma-pt')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byKey(const ValueKey('idioma-pt')), matching: find.text('Baixar')));
    await t.pumpAndSettle();
    expect(amb.modelos.baixados, contains('pt'));
    expect(find.descendant(of: find.byKey(const ValueKey('idioma-pt')), matching: find.text('Remover')),
        findsOneWidget);
  });

  testWidgets('REGRESSÃO: plugin ausente mostra o motivo e "Tentar de novo"', (t) async {
    amb.modelos.erro = pluginAusente;
    await abrir(t);
    expect(find.textContaining('tradutor do aparelho não carregou'), findsWidgets);
    expect(find.text('Tentar de novo'), findsWidgets);
    expect(find.textContaining('MissingPluginException'), findsNothing);
    // o problema some: tentar de novo volta ao normal
    amb.modelos.erro = null;
    await t.tap(find.text('Tentar de novo').first);
    await t.pumpAndSettle();
    expect(find.text('Tentar de novo'), findsNothing);
  });

  testWidgets('ligar a Groq pede a chave, guarda no cofre e vira o 1º da lista', (t) async {
    await abrir(t);
    final groq = find.byKey(const ValueKey('motor-groq'));
    final chavegroq = find.descendant(of: groq, matching: find.byType(Switch));
    await t.scrollUntilVisible(chavegroq, 200);
    await t.ensureVisible(chavegroq);
    await t.pumpAndSettle();
    await t.tap(chavegroq);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('campo-chave')), 'gsk_teste');
    await t.tap(find.text('Salvar'));
    await t.pumpAndSettle();
    expect(proc.prefs.cadeia, ['groq']);
    expect(amb.cofre.m['chave_groq'], 'gsk_teste');
    expect(find.descendant(of: groq, matching: find.text('1. Groq (IA)')), findsOneWidget);
  });

  testWidgets('cancelar sem chave não liga o motor', (t) async {
    await abrir(t);
    final deepl = find.byKey(const ValueKey('motor-deepl'));
    final chavedeepl = find.descendant(of: deepl, matching: find.byType(Switch));
    await t.scrollUntilVisible(chavedeepl, 200);
    await t.ensureVisible(chavedeepl);
    await t.pumpAndSettle();
    await t.tap(chavedeepl);
    await t.pumpAndSettle();
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect(proc.prefs.cadeia, isEmpty);
  });
}
