// Diálogos de pasta: criar/editar (nome, cor, capa) e escolher o destino
// ao mover.
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../dados/biblioteca.dart';
import '../../dados/indice.dart';
import '../../servicos/arquivos.dart';

/// O que o diálogo de pasta devolve. [capa]: null = não mexer; vazio = automática.
class EdicaoPasta {
  final String nome;
  final int cor;
  final Uint8List? capa;
  EdicaoPasta(this.nome, this.cor, this.capa);
}

class DialogoPasta extends StatefulWidget {
  final Pasta? pasta; // null = nova
  const DialogoPasta({super.key, this.pasta});
  @override
  State<DialogoPasta> createState() => _DialogoPastaState();
}

class _DialogoPastaState extends State<DialogoPasta> {
  late final _nome = TextEditingController(text: widget.pasta?.nome ?? '');
  late int _cor = widget.pasta?.cor ?? coresPasta.first;
  Uint8List? _capa;
  String? _rotuloCapa;

  Future<void> _escolherCapa() async {
    final es = await escolherArquivos();
    if (es == null || es.isEmpty) return;
    final e = es.firstWhere((x) => extensoesImagem.any((ext) => x.nome.toLowerCase().endsWith(ext)), orElse: () => es.first);
    final bytes = await e.ler();
    await limparCopias(es);
    if (dimensoes(bytes) == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Escolha uma imagem.')));
      return;
    }
    setState(() {
      _capa = bytes;
      _rotuloCapa = e.nome;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.pasta == null ? 'Nova pasta' : 'Editar pasta'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            key: const ValueKey('nome-pasta'),
            controller: _nome,
            autofocus: widget.pasta == null,
            decoration: const InputDecoration(labelText: 'Nome', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in coresPasta)
              InkWell(
                onTap: () => setState(() => _cor = c),
                customBorder: const CircleBorder(),
                child: CircleAvatar(
                  radius: 16,
                  backgroundColor: Color(c),
                  child: _cor == c ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
                ),
              ),
          ]),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.image_outlined),
            label: Text(_rotuloCapa == null ? 'Escolher capa' : 'Capa: $_rotuloCapa', overflow: TextOverflow.ellipsis),
            onPressed: _escolherCapa,
          ),
          if (widget.pasta?.capaPropria == true)
            TextButton(
              onPressed: () => setState(() {
                _capa = Uint8List(0);
                _rotuloCapa = 'automática';
              }),
              child: const Text('Voltar à capa automática'),
            ),
          const Text('Sem capa escolhida: a 1ª página do 1º capítulo.', style: TextStyle(fontSize: 12)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () => Navigator.pop(context, EdicaoPasta(_nome.text, _cor, _capa)),
          child: Text(widget.pasta == null ? 'Criar' : 'Salvar'),
        ),
      ],
    );
  }
}

/// Escolhe a pasta de destino. Devolve '' para a raiz, null se cancelar.
/// [proibidas]: pastas sendo movidas (nem elas nem as de dentro servem).
Future<String?> escolherDestino(BuildContext context, Indice indice, Set<String> proibidas) {
  final bloqueadas = {for (final id in proibidas) ...indice.descendentes(id)};
  final itens = <(Pasta, int)>[];
  void descer(String? pai, int nivel) {
    for (final p in indice.subpastas(pai)) {
      if (bloqueadas.contains(p.id)) continue;
      itens.add((p, nivel));
      descer(p.id, nivel + 1);
    }
  }

  descer(null, 0);
  return showDialog<String>(
    context: context,
    builder: (_) => SimpleDialog(
      title: const Text('Mover para'),
      children: [
        ListTile(leading: const Icon(Icons.home_outlined), title: const Text('Biblioteca (início)'), onTap: () => Navigator.pop(context, '')),
        for (final (p, nivel) in itens)
          ListTile(
            contentPadding: EdgeInsets.only(left: 16.0 + 20 * (nivel + 1), right: 16),
            leading: Icon(Icons.folder, color: Color(p.cor)),
            title: Text(p.nome),
            onTap: () => Navigator.pop(context, p.id),
          ),
      ],
    ),
  );
}
