import 'package:material_ui/material_ui.dart';

import '../dados/biblioteca.dart';
import '../nucleo/motor.dart';
import '../nucleo/texto.dart';
import '../servicos/arquivos.dart';
import '../servicos/processador.dart';
import '../servicos/traducao/motor.dart';
import 'config.dart';
import 'leitor.dart';

const estilos = {'auto': 'Automático (igual ao original)', 'maiusculas': 'TUDO MAIÚSCULO', 'normal': 'Normal'};
const modosSfx = {
  'auto': 'Automático (dicionário; o resto fica original)',
  'traduzir': 'Traduzir tudo',
  'manter': 'Nunca mexer no desenho',
};

class Inicio extends StatelessWidget {
  const Inicio({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tradutor de Mangá'),
        actions: [
          ListenableBuilder(
            listenable: processador,
            builder: (context, _) => PopupMenuButton<String>(
              icon: const Icon(Icons.sort),
              tooltip: 'Ordenar capítulos',
              onSelected: processador.mudarOrdem,
              itemBuilder: (_) => [
                for (final e in ordens.entries)
                  CheckedPopupMenuItem(value: e.key, checked: processador.bib.ordem == e.key, child: Text(e.value)),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Configurações',
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const Configuracoes())),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _novo(context),
        icon: const Icon(Icons.add),
        label: const Text('Novo capítulo'),
      ),
      body: ListenableBuilder(
        listenable: processador,
        builder: (context, _) {
          final caps = processador.bib.ordenados();
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            children: [
              if (processador.aviso != null)
                Card(child: ListTile(leading: const Icon(Icons.info_outline), title: Text(processador.aviso!))),
              if (caps.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Nenhum capítulo ainda.\nToque em "Novo capítulo" e escolha as páginas '
                      '(imagens, .zip ou .cbz).', textAlign: TextAlign.center),
                ),
              for (final c in caps) _ItemCapitulo(c),
            ],
          );
        },
      ),
    );
  }

  Future<void> _novo(BuildContext context) async {
    final cfg = await showModalBottomSheet<(Config, String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _NovoCapitulo(processador.bib.ultimaConfig()),
    );
    if (cfg == null || !context.mounted) return;
    final entradas = await escolherArquivos();
    if (entradas == null || !context.mounted) return;
    final aviso = ScaffoldMessenger.of(context);
    aviso.showSnackBar(const SnackBar(content: Text('Copiando as páginas...')));
    final cap = await processador.bib.importar(cfg.$2, entradas, cfg.$1, ordemPaginas: cfg.$3);
    await limparCopias(entradas);
    aviso.hideCurrentSnackBar();
    if (cap == null) {
      aviso.showSnackBar(const SnackBar(content: Text('Nenhuma imagem válida nos arquivos escolhidos.')));
      return;
    }
    processador.enfileirar(cap);
    if (context.mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => Leitor(cap.nome)));
    }
  }
}

class _ItemCapitulo extends StatelessWidget {
  final Capitulo c;
  const _ItemCapitulo(this.c);

  @override
  Widget build(BuildContext context) {
    final total = c.paginas.length;
    final String info;
    Color? cor;
    if (c.ativo) {
      info = '${c.status == 'fila' ? 'Na fila' : 'Traduzindo'} ${c.feitas}/$total';
      cor = Colors.amber;
    } else if (c.falhas > 0) {
      info = '${c.falhas} pág. com falha';
      cor = Colors.redAccent;
    } else {
      info = '$total páginas';
    }
    return Card(
      child: ListTile(
        leading: const Icon(Icons.menu_book_outlined),
        title: Text(c.nome),
        subtitle: c.ativo && total > 0
            ? Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(value: c.feitas / total),
              )
            : Text('${idiomas[c.cfg.origem]?.nome ?? c.cfg.origem} → ${destinos[c.cfg.destino] ?? c.cfg.destino}'),
        trailing: Text(info, style: TextStyle(color: cor)),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Leitor(c.nome))),
      ),
    );
  }
}

class _NovoCapitulo extends StatefulWidget {
  final Config inicial;
  const _NovoCapitulo(this.inicial);
  @override
  State<_NovoCapitulo> createState() => _NovoCapituloState();
}

class _NovoCapituloState extends State<_NovoCapitulo> {
  late String de = widget.inicial.origem, para = widget.inicial.destino;
  late String estilo = widget.inicial.estilo, sfx = widget.inicial.sfx;
  // motor desligado depois do último capítulo: volta ao padrão
  late String tradutor = widget.inicial.tradutor == 'mlkit' || processador.prefs.cadeia.contains(widget.inicial.tradutor)
      ? widget.inicial.tradutor
      : '';
  String ordemPaginas = 'auto';
  final nome = TextEditingController();

  Widget _campo(String rotulo, String valor, Map<String, String> opcoes, ValueChanged<String> mudar) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          initialValue: opcoes.containsKey(valor) ? valor : opcoes.keys.first,
          isExpanded: true,
          decoration: InputDecoration(labelText: rotulo, border: const OutlineInputBorder()),
          items: [for (final e in opcoes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => mudar(v!)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Novo capítulo', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          _campo('Idioma original', de, {for (final e in idiomas.entries) e.key: e.value.nome}, (v) => de = v),
          _campo('Traduzir para', para, destinos, (v) => para = v),
          _campo('Tradutor', tradutor, {
            '': 'Padrão (${nomeMotor(processador.prefs.padrao)})',
            for (final id in processador.prefs.cadeia) id: nomeMotor(id),
            'mlkit': infoMlKit.nome,
          }, (v) => tradutor = v),
          _campo('Estilo das letras', estilo, estilos, (v) => estilo = v),
          _campo('Onomatopeias e texto no desenho', sfx, modosSfx, (v) => sfx = v),
          _campo('Ordem das páginas (imagens soltas)', ordemPaginas, ordensPaginas, (v) => ordemPaginas = v),
          TextField(
            controller: nome,
            decoration: const InputDecoration(labelText: 'Nome do capítulo (opcional)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Escolher páginas'),
            onPressed: () => Navigator.pop(
                context,
                (
                  Config(origem: de, destino: para, estilo: estilo, sfx: sfx, tradutor: tradutor),
                  nome.text.trim(),
                  ordemPaginas
                )),
          ),
        ],
      ),
    );
  }
}
