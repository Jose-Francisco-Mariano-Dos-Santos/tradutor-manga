// Casca do app: navegação embaixo com 4 destinos do mesmo nível
// (Biblioteca, Favoritos, Perfil, Ajustes). Cada aba guarda o seu estado.
import 'package:material_ui/material_ui.dart';

import '../servicos/processador.dart';
import 'config.dart';
import 'inicio.dart';
import 'perfil.dart';

class Casa extends StatefulWidget {
  final Processador? proc; // injetável nos testes
  const Casa({super.key, this.proc});
  @override
  State<Casa> createState() => _CasaState();
}

class _CasaState extends State<Casa> {
  var _aba = 0;

  @override
  Widget build(BuildContext context) {
    final abas = [
      Inicio(proc: widget.proc),
      Inicio(proc: widget.proc, somenteFavoritos: true),
      TelaPerfil(proc: widget.proc),
      const Configuracoes(),
    ];
    return PopScope(
      // voltar numa aba que não é a Biblioteca leva para a Biblioteca
      canPop: _aba == 0,
      onPopInvokedWithResult: (feito, _) {
        if (!feito) setState(() => _aba = 0);
      },
      child: Scaffold(
        body: IndexedStack(index: _aba, children: abas),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _aba,
          onDestinationSelected: (i) => setState(() => _aba = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.auto_stories_outlined), selectedIcon: Icon(Icons.auto_stories), label: 'Biblioteca'),
            NavigationDestination(icon: Icon(Icons.star_outline), selectedIcon: Icon(Icons.star), label: 'Favoritos'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Perfil'),
            NavigationDestination(icon: Icon(Icons.tune_outlined), selectedIcon: Icon(Icons.tune), label: 'Ajustes'),
          ],
        ),
      ),
    );
  }
}
