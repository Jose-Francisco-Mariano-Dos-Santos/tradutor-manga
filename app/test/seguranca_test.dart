// Fase 6: senha do app — hash PBKDF2 (vetores da RFC), espera após erros,
// bloqueio ao voltar do 2º plano, apps recentes (FLAG_SECURE) e telas.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tradutor_manga/dados/seguranca.dart';
import 'package:tradutor_manga/servicos/bloqueio.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/ui/bloqueio.dart';
import 'package:tradutor_manga/ui/config.dart';

import 'fakes.dart';

/// Espera algo que roda fora do relógio falso (hash em outro isolate).
Future<void> esperar(WidgetTester t, bool Function() feito) async {
  for (var i = 0; i < 100 && !feito(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump();
  }
}

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

class BiometriaFalsa implements Biometria {
  bool tem = true, aceita = true;
  int pedidos = 0;
  @override
  Future<bool> disponivel() async => tem;
  @override
  Future<bool> autenticar() async {
    pedidos++;
    return aceita;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PBKDF2-HMAC-SHA256 (vetores de teste da RFC 7914)', () {
    test('1, 2 e 4096 iterações', () {
      final p = utf8.encode('password'), s = utf8.encode('salt');
      expect(hex(pbkdf2(p, s, 1, 32)), '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
      expect(hex(pbkdf2(p, s, 2, 32)), 'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43');
      expect(hex(pbkdf2(p, s, 4096, 32)), 'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a');
    });
    test('comparação sem atalho', () {
      expect(iguais([1, 2, 3], [1, 2, 3]), isTrue);
      expect(iguais([1, 2, 3], [1, 2, 4]), isFalse);
      expect(iguais([1, 2], [1, 2, 3]), isFalse);
    });
  });

  group('Seguranca', () {
    late CofreMemoria cofre;
    var agora = DateTime(2026, 11, 29, 12);
    setUp(() {
      cofre = CofreMemoria();
      agora = DateTime(2026, 11, 29, 12);
    });
    Future<Seguranca> abrir() async => (Seguranca(cofre, agora: () => agora, iteracoes: 500))..carregar();

    test('só o hash com sal fica no cofre; confere certa e errada', () async {
      final s = await abrir();
      expect(s.ativa, isFalse);
      expect(() => s.definirSenha('123'), throwsArgumentError); // curta demais
      await s.definirSenha('4821');
      expect(cofre.m['senha_hash'], startsWith(r'pbkdf2-sha256$500$'));
      expect(cofre.m.values.join(), isNot(contains('4821')));
      final outra = Seguranca(cofre, iteracoes: 500);
      await outra.definirSenha('4821');
      expect(cofre.m['senha_hash'], isNot(s.toString())); // sal novo a cada vez
      final t = await abrir();
      await t.carregar();
      expect(await t.conferir('4821'), isTrue);
      expect(await t.conferir('4822'), isFalse);
    });

    test('5 erros seguidos: espera de 30 s (dobra a cada erro) e sobrevive a reabrir o app', () async {
      final s = await abrir();
      await s.definirSenha('4821');
      for (var i = 0; i < errosLivres; i++) {
        expect(await s.conferir('0000'), isFalse);
      }
      expect(s.espera!.inSeconds, inInclusiveRange(29, 30));
      expect(await s.conferir('4821'), isFalse); // nem a certa durante a espera
      final reaberta = Seguranca(cofre, agora: () => agora, iteracoes: 500);
      await reaberta.carregar();
      expect(reaberta.espera, isNotNull); // fechar o app não zera
      agora = agora.add(const Duration(seconds: 31));
      expect(await reaberta.conferir('0000'), isFalse);
      expect(reaberta.espera!.inSeconds, inInclusiveRange(59, 60)); // dobrou
      agora = agora.add(const Duration(seconds: 61));
      expect(await reaberta.conferir('4821'), isTrue);
      expect(reaberta.espera, isNull);
    });
  });

  group('Bloqueio', () {
    late CofreMemoria cofre;
    late BiometriaFalsa bio;
    late List<Object?> janela;
    var agora = DateTime(2026, 11, 29, 12);
    const canal = MethodChannel('tradutor/janela');
    setUp(() {
      cofre = CofreMemoria();
      bio = BiometriaFalsa();
      janela = [];
      agora = DateTime(2026, 11, 29, 12);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(canal, (c) async {
        janela.add(c.arguments);
        return null;
      });
    });
    Future<Bloqueio> novo() async {
      final b = Bloqueio(biometria: bio, janela: canal, agora: () => agora);
      await b.iniciar(cofre, iteracoes: 500);
      return b;
    }

    test('sem senha: nunca bloqueia e a tela não fica protegida', () async {
      final b = await novo();
      expect(b.bloqueado, isFalse);
      b.didChangeAppLifecycleState(AppLifecycleState.paused);
      agora = agora.add(const Duration(hours: 1));
      b.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(b.bloqueado, isFalse);
      expect(janela.last, isFalse);
    });

    test('com senha: bloqueia ao abrir e ao voltar depois de N minutos; seletor de arquivos não conta', () async {
      final b0 = await novo();
      await b0.ligar('4821');
      expect(janela.last, isTrue); // some dos apps recentes
      await b0.configurar(minutos: 5);
      final b = await novo(); // app aberto de novo
      expect(b.bloqueado, isTrue);
      expect(await b.desbloquear('9999'), isFalse);
      expect(await b.desbloquear('4821'), isTrue);
      // saiu 4 min: não pede
      b.didChangeAppLifecycleState(AppLifecycleState.paused);
      agora = agora.add(const Duration(minutes: 4));
      b.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(b.bloqueado, isFalse);
      // saiu 5 min: pede
      b.didChangeAppLifecycleState(AppLifecycleState.paused);
      agora = agora.add(const Duration(minutes: 5));
      b.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(b.bloqueado, isTrue);
      await b.desbloquear('4821');
      // escolhendo arquivos (o seletor leva o app ao 2º plano): não pede
      await b.semBloquear(() async {
        b.didChangeAppLifecycleState(AppLifecycleState.paused);
        agora = agora.add(const Duration(hours: 1));
      });
      b.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(b.bloqueado, isFalse);
    });

    test('biometria: só se ligada; tirar a senha pede a atual e libera a tela', () async {
      final b = await novo();
      await b.ligar('4821');
      expect(await b.desbloquearComBiometria(), isFalse); // desligada
      await b.configurar(biometria: true);
      b.bloqueado = true;
      expect(await b.desbloquearComBiometria(), isTrue);
      expect(b.bloqueado, isFalse);
      expect(await b.desligar('0000'), isFalse);
      expect(await b.desligar('4821'), isTrue);
      expect(b.seg.ativa, isFalse);
      expect(janela.last, isFalse);
    });

    testWidgets('tela: cobre o app; senha errada avisa; certa mostra o que estava aberto', (t) async {
      late Bloqueio b;
      await t.runAsync(() async {
        final b0 = await novo();
        await b0.ligar('4821');
        b = await novo();
      });
      bio.tem = false;
      await t.pumpWidget(MaterialApp(
        home: const Scaffold(body: Text('conteúdo secreto')),
        builder: (context, child) => Porteiro(b: b, child: child!),
      ));
      await t.pump();
      expect(find.byType(TelaBloqueio), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('senha-bloqueio')), '0000');
      await t.tap(find.text('Entrar'));
      await esperar(t, () => find.text('Senha errada.').evaluate().isNotEmpty);
      expect(find.text('Senha errada.'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('senha-bloqueio')), '4821');
      await t.tap(find.text('Entrar'));
      await esperar(t, () => !b.bloqueado);
      expect(find.byType(TelaBloqueio), findsNothing);
      expect(find.text('conteúdo secreto'), findsOneWidget);
    });

    testWidgets('configurações: criar senha avisa que esquecer = apagar os dados', (t) async {
      final amb = AmbienteFalso();
      late Processador proc;
      late Bloqueio b;
      await t.runAsync(() async {
        proc = Processador(amb);
        await proc.iniciar();
        b = await novo();
      });
      await t.pumpWidget(MaterialApp(home: Configuracoes(modelos: amb.modelos, proc: proc, bloq: b)));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey('criar-senha')), 300);
      await t.tap(find.byKey(const ValueKey('criar-senha')));
      await t.pumpAndSettle();
      expect(find.textContaining('apagar os dados do app'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('senha-0')), '4821');
      await t.enterText(find.byKey(const ValueKey('senha-1')), '4821');
      await t.tap(find.text('OK'));
      await esperar(t, () => b.seg.ativa);
      await t.pumpAndSettle();
      expect(b.seg.ativa, isTrue);
      expect(find.text('Trocar senha'), findsOneWidget);
      amb.apagar();
    });
  });
}
