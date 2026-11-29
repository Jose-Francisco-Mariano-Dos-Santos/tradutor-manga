// Perfil: nome, descrição, foto (GIF/WebP animados continuam animados,
// recortada em círculo) e os números por faixa de tempo.
import 'package:material_ui/material_ui.dart';

import '../dados/biblioteca.dart';
import '../dados/perfil.dart';
import '../servicos/arquivos.dart';
import '../servicos/processador.dart';

class TelaPerfil extends StatefulWidget {
  final Processador? proc;
  const TelaPerfil({super.key, this.proc});
  @override
  State<TelaPerfil> createState() => _TelaPerfilState();
}

class _TelaPerfilState extends State<TelaPerfil> {
  Processador get p => widget.proc ?? processador;
  String _faixa = faixasPerfil.keys.elementAt(1); // 7 dias

  Future<void> _trocarFoto() async {
    final es = await escolherArquivos();
    if (es == null || es.isEmpty) return;
    final e = es.first;
    final bytes = await e.ler();
    await limparCopias(es);
    if (dimensoes(bytes) == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Escolha uma imagem (PNG, JPG, GIF ou WebP).')));
      return;
    }
    final ext = e.nome.contains('.') ? e.nome.split('.').last : 'img';
    setState(() => p.perfil.definirFoto(bytes, ext));
  }

  Future<void> _editar() async {
    final nome = TextEditingController(text: p.perfil.nome), desc = TextEditingController(text: p.perfil.descricao);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Editar perfil'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            key: const ValueKey('perfil-nome'),
            controller: nome,
            maxLength: 40,
            decoration: const InputDecoration(labelText: 'Nome', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('perfil-desc'),
            controller: desc,
            maxLength: 200,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salvar')),
        ],
      ),
    );
    if (ok == true) setState(() => p.perfil.editar(nome: nome.text, descricao: desc.text));
  }

  @override
  Widget build(BuildContext context) {
    final perfil = p.perfil;
    final r = p.eventos.resumo(faixasPerfil[_faixa]);
    final foto = perfil.foto;
    final c = perfil.criado;
    final tema = Theme.of(context);
    Widget numero(String rotulo, int valor, IconData icone) => Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icone, color: tema.colorScheme.primary),
              const SizedBox(height: 6),
              Text('$valor', key: ValueKey('num-$rotulo'), style: tema.textTheme.headlineSmall),
              Text(rotulo, style: tema.textTheme.bodySmall),
            ]),
          ),
        );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Perfil'),
        actions: [IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Editar perfil', onPressed: _editar)],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          GestureDetector(
            onTap: _trocarFoto,
            child: CircleAvatar(
              radius: 44,
              backgroundColor: tema.colorScheme.primaryContainer,
              child: ClipOval(
                child: foto != null && foto.existsSync()
                    ? Image.file(foto, width: 88, height: 88, fit: BoxFit.cover, gaplessPlayback: true,
                        errorBuilder: (_, _, _) => const Icon(Icons.person, size: 44))
                    : Text(perfil.nome.isEmpty ? '?' : perfil.nome.characters.first.toUpperCase(),
                        style: tema.textTheme.headlineMedium),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(perfil.nome.isEmpty ? 'Sem nome' : perfil.nome, style: tema.textTheme.titleLarge),
              if (perfil.descricao.isNotEmpty) Text(perfil.descricao),
              Text('Desde ${c.day.toString().padLeft(2, '0')}/${c.month.toString().padLeft(2, '0')}/${c.year}',
                  style: tema.textTheme.bodySmall),
            ]),
          ),
        ]),
        Row(children: [
          TextButton.icon(onPressed: _trocarFoto, icon: const Icon(Icons.photo_outlined), label: const Text('Trocar foto')),
          if (foto != null)
            TextButton(onPressed: () => setState(() => perfil.definirFoto(null, '')), child: const Text('Remover foto')),
        ]),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<String>(
            segments: [for (final f in faixasPerfil.keys) ButtonSegment(value: f, label: Text(f))],
            selected: {_faixa},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _faixa = s.first),
          ),
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.7,
          children: [
            numero('Capítulos lidos', r.lidos, Icons.menu_book),
            numero('Páginas lidas', r.paginasLidas, Icons.auto_stories),
            numero('Capítulos traduzidos', r.traduzidos, Icons.translate),
            numero('Páginas traduzidas', r.paginasTraduzidas, Icons.layers_outlined),
            numero('Favoritados', r.favoritados, Icons.star_outline),
            numero('Compartilhados', r.compartilhados, Icons.share_outlined),
          ],
        ),
        const SizedBox(height: 8),
        Text('Na biblioteca agora: ${p.bib.visiveis().length} capítulo(s), ${p.bib.indice.pastas.length} pasta(s).',
            style: tema.textTheme.bodySmall),
      ]),
    );
  }
}
