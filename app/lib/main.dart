import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'dados/preferencias.dart';
import 'servicos/bloqueio.dart';
import 'servicos/processador.dart';
import 'ui/bloqueio.dart';
import 'ui/casa.dart';
import 'ui/logo.dart';
import 'ui/tema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // aparência antes do 1º quadro (sem piscar o tema padrão)
  aparencia.carregar(File('${(await getApplicationDocumentsDirectory()).path}/aparencia.json'));
  runApp(App(iniciando: Future.wait([processador.iniciar(), bloqueio.iniciar(CofreSeguro())])));
}

class App extends StatelessWidget {
  final Future<void> iniciando;
  const App({super.key, required this.iniciando});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: aparencia,
      builder: (context, _) {
        final a = aparencia.atual;
        final escuro = a.escuro;
        return MaterialApp(
          title: 'Tradutor de Mangá',
          debugShowCheckedModeBanner: false,
          themeMode: escuro == null ? ThemeMode.system : (escuro ? ThemeMode.dark : ThemeMode.light),
          theme: temaDe(a, escuro: false),
          darkTheme: temaDe(a, escuro: true),
          home: FutureBuilder(
            future: iniciando,
            builder: (context, s) => s.connectionState == ConnectionState.done ? const Casa() : const _Abertura(),
          ),
          // tamanho do texto escolhido em Aparência, por cima do do sistema;
          // senha: a tela de bloqueio fica por cima de todas as telas
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: _Escala(mq.textScaler, a.escalaTexto)),
              child: Porteiro(child: child!),
            );
          },
        );
      },
    );
  }
}

class _Escala extends TextScaler {
  final TextScaler base;
  final double fator;
  const _Escala(this.base, this.fator);
  @override
  double scale(double fontSize) => base.scale(fontSize) * fator;
  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.scale(14) / 14 * fator;
  @override
  bool operator ==(Object o) => o is _Escala && o.base == base && o.fator == fator;
  @override
  int get hashCode => Object.hash(base, fator);
}

class _Abertura extends StatelessWidget {
  const _Abertura();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const LogoAnimado(tamanho: 160, voltas: 99),
            const SizedBox(height: 16),
            Text('Tradutor de Mangá', style: context.textos.titleLarge),
          ]),
        ),
      );
}
