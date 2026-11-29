// Lixeira: capítulos apagados ficam 30 dias; restaurar ou apagar de vez.
import 'package:material_ui/material_ui.dart';

import '../../dados/indice.dart';
import '../../servicos/processador.dart';

class Lixeira extends StatelessWidget {
  final Processador? proc;
  const Lixeira({super.key, this.proc});

  Future<bool> _confirmar(BuildContext context, String titulo, String texto) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apagar de vez')),
          ],
        ),
      ) ==
      true;

  @override
  Widget build(BuildContext context) {
    final p = proc ?? processador;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final indice = p.bib.indice;
        final agora = DateTime.now().millisecondsSinceEpoch / 1000;
        final nomes = indice.lixeira..sort((a, b) => indice.caps[b]!.apagadoEm!.compareTo(indice.caps[a]!.apagadoEm!));
        return Scaffold(
          appBar: AppBar(
            title: const Text('Lixeira'),
            actions: [
              if (nomes.isNotEmpty)
                TextButton(onPressed: () => p.restaurar(nomes), child: const Text('Restaurar tudo')),
              if (nomes.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.delete_forever),
                  tooltip: 'Esvaziar',
                  onPressed: () async {
                    if (await _confirmar(context, 'Esvaziar a lixeira?', '${nomes.length} capítulo(s) saem do aparelho.')) {
                      p.esvaziarLixeira();
                    }
                  },
                ),
            ],
          ),
          body: nomes.isEmpty
              ? const Center(child: Text('A lixeira está vazia.'))
              : ListView(children: [
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Capítulos apagados ficam aqui $diasNaLixeira dias e depois saem do aparelho.'),
                  ),
                  for (final n in nomes)
                    ListTile(
                      key: ValueKey('lixo-$n'),
                      leading: const Icon(Icons.menu_book_outlined),
                      title: Text(n),
                      subtitle: Text(
                          'apagado de vez em ${(diasNaLixeira - (agora - indice.caps[n]!.apagadoEm!) / 86400).ceil().clamp(0, diasNaLixeira)} dia(s)'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(icon: const Icon(Icons.restore), tooltip: 'Restaurar', onPressed: () => p.restaurar([n])),
                        IconButton(
                          icon: const Icon(Icons.delete_forever_outlined),
                          tooltip: 'Apagar de vez',
                          onPressed: () async {
                            if (await _confirmar(context, 'Apagar de vez?', '"$n" sai do aparelho.')) p.esvaziarLixeira([n]);
                          },
                        ),
                      ]),
                    ),
                ]),
        );
      },
    );
  }
}
