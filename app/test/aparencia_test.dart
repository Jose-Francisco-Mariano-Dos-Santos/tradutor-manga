// Fase 8: temas (contraste WCAG AA em todo preset e toda cor de destaque),
// salvar/carregar, grade ↔ lista lembrada, tela de Aparência e logo animado.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tradutor_manga/dados/aparencia.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/ui/aparencia.dart';
import 'package:tradutor_manga/ui/inicio.dart';
import 'package:tradutor_manga/ui/logo.dart';
import 'package:tradutor_manga/ui/tema.dart';

import 'fakes.dart';

void main() {
  group('contraste', () {
    test('fórmula do WCAG: preto x branco = 21, igual = 1', () {
      expect(contraste(0xFF000000, 0xFFFFFFFF), closeTo(21, 0.01));
      expect(contraste(0xFF777777, 0xFF777777), 1);
    });

    void conferir(Aparencia a, String nome) {
      for (final escuro in [true, false]) {
        final p = a.paleta(escuro: escuro);
        expect(contraste(p.texto, p.fundo), greaterThanOrEqualTo(7), reason: '$nome texto/fundo');
        expect(contraste(p.texto, p.superficie), greaterThanOrEqualTo(7), reason: '$nome texto/superfície');
        expect(contraste(p.destaque, p.fundo), greaterThanOrEqualTo(3), reason: '$nome destaque/fundo');
        expect(contraste(p.sobreDestaque, p.destaque), greaterThanOrEqualTo(4.5), reason: '$nome botão');
      }
    }

    test('todo tema pronto, claro e escuro, é legível (AA)', () {
      for (final p in presets) {
        for (final f in fundos.keys) {
          conferir(Aparencia(preset: p.id, fundo: f), '${p.id}/$f');
        }
      }
    });

    test('toda cor de destaque em todo fundo é legível (ajuste automático)', () {
      for (final c in [...coresDestaque, 0xFFFFFF00, 0xFF000080]) {
        for (final f in fundos.keys) {
          conferir(Aparencia(destaque: c, fundo: f), '${c.toRadixString(16)}/$f');
        }
      }
      // amarelo no fundo claro escurece; azul-marinho no escuro clareia
      expect(Aparencia(destaque: 0xFFFFFF00, fundo: 'claro').paleta(escuro: false).destaque, isNot(0xFFFFFF00));
      expect(Aparencia(destaque: 0xFF000080).paleta(escuro: true).destaque, isNot(0xFF000080));
      // a cor que já serve fica igual
      expect(Aparencia().paleta(escuro: true).destaque, 0xFFE94560);
    });
  });

  group('salvar', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('aparencia_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('grava e lê de volta; arquivo estragado = padrão', () {
      final arq = ArquivoAparencia(File('${dir.path}/aparencia.json'));
      arq.gravar(Aparencia(preset: 'amoled', destaque: 0xFF3DD68C, fundo: 'sistema', cantosRetos: true, escalaTexto: 1.2, grade: false));
      final a = arq.ler();
      expect((a.preset, a.destaque, a.fundo, a.cantosRetos, a.escalaTexto, a.grade),
          ('amoled', 0xFF3DD68C, 'sistema', true, 1.2, false));
      expect(a.escuro, isNull); // segue o celular
      File('${dir.path}/aparencia.json').writeAsStringSync('{"preset": "nao-existe", "escalaTexto": 9');
      expect(arq.ler().preset, 'escuro_rosa');
      File('${dir.path}/aparencia.json').writeAsStringSync('{"preset": "nao-existe", "escalaTexto": 9}');
      expect((arq.ler().preset, arq.ler().escalaTexto), ('escuro_rosa', 1.3));
    });

    test('tema de todo preset monta sem erro (claro e escuro)', () {
      for (final p in presets) {
        final t = temaDe(Aparencia(preset: p.id), escuro: p.escuro);
        expect(t.colorScheme.primary, Color(Aparencia(preset: p.id).paleta(escuro: p.escuro).destaque));
        expect(t.extension<CoresExtras>(), isNotNull);
      }
    });
  });

  group('telas', () {
    late AmbienteFalso amb;
    late Processador proc;
    setUp(() async {
      aparencia.atual = Aparencia();
      amb = AmbienteFalso();
      proc = Processador(amb);
      await proc.iniciar();
      final c = (await proc.bib.importar('Cap 1', [Entrada('1.png', () async => png(800, 1200))], const Config()))!;
      c.status = 'pronto';
      c.salvar();
    });
    tearDown(() => amb.apagar());

    Widget app(Widget home) => ListenableBuilder(
          listenable: aparencia,
          builder: (_, _) => MaterialApp(theme: temaDe(aparencia.atual, escuro: true), home: home),
        );

    testWidgets('biblioteca alterna grade ↔ lista e lembra', (t) async {
      await t.pumpWidget(app(Inicio(proc: proc)));
      await t.pumpAndSettle();
      expect(find.byType(GridView), findsNothing); // SliverGrid dentro do CustomScrollView
      expect(find.byType(SliverGrid), findsOneWidget);
      await t.tap(find.byTooltip('Ver em lista'));
      await t.pumpAndSettle();
      expect(aparencia.atual.grade, isFalse);
      expect(find.byType(SliverGrid), findsNothing);
      expect(find.byKey(const ValueKey('cap-Cap 1')), findsOneWidget);
    });

    testWidgets('escolher um tema muda as cores na hora; personalizar e voltar', (t) async {
      await t.pumpWidget(app(const TelaAparencia()));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('preset-verde_escuro')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('preset-verde_escuro')));
      await t.pumpAndSettle();
      expect(aparencia.atual.preset, 'verde_escuro');
      final cor = Theme.of(t.element(find.byType(TelaAparencia))).colorScheme.primary;
      expect(cor, const Color(0xFF3DD68C));
      await t.dragUntilVisible(find.text('Personalizar'), find.byType(ListView).first, const Offset(0, -200));
      await t.tap(find.text('Personalizar'));
      await t.pumpAndSettle();
      aparencia.mudar((a) => a.cantosRetos = true);
      await t.pumpAndSettle();
      await t.dragUntilVisible(find.text('Voltar ao tema'), find.byType(ListView).first, const Offset(0, -200));
      await t.pumpAndSettle();
      await t.tap(find.text('Voltar ao tema'));
      await t.pumpAndSettle();
      expect(aparencia.atual.personalizada, isFalse);
      expect(aparencia.atual.preset, 'verde_escuro');
    });

    testWidgets('biblioteca vazia mostra o logo e o botão; a animação termina', (t) async {
      proc.bib.apagar(proc.bib.capitulo('Cap 1')!);
      await t.pumpWidget(app(Inicio(proc: proc)));
      await t.pumpAndSettle(); // não fica preso: o logo toca 2 vezes e para
      expect(find.byType(LogoAnimado), findsOneWidget);
      expect(find.text('Adicionar capítulo'), findsOneWidget);
      expect(find.text('Receber de outro aparelho'), findsOneWidget);
    });
  });
}
