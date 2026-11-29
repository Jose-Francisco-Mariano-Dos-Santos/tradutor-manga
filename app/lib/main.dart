import 'package:material_ui/material_ui.dart';

import 'dados/preferencias.dart';
import 'servicos/bloqueio.dart';
import 'servicos/processador.dart';
import 'ui/bloqueio.dart';
import 'ui/inicio.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future.wait([processador.iniciar(), bloqueio.iniciar(CofreSeguro())]);
  runApp(const App());
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    const destaque = Color(0xFFE94560);
    return MaterialApp(
      title: 'Tradutor de Mangá',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: destaque, brightness: Brightness.dark),
        scaffoldBackgroundColor: const Color(0xFF111111),
        useMaterial3: true,
      ),
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: destaque), useMaterial3: true),
      home: const Inicio(),
      // senha: a tela de bloqueio fica por cima de todas as telas
      builder: (context, child) => Porteiro(child: child!),
    );
  }
}
