import 'package:material_ui/material_ui.dart';

import '../nucleo/texto.dart';
import '../servicos/processador.dart';
import '../servicos/tradutor.dart';

class Configuracoes extends StatefulWidget {
  const Configuracoes({super.key});
  @override
  State<Configuracoes> createState() => _ConfiguracoesState();
}

class _ConfiguracoesState extends State<Configuracoes> {
  final _baixados = <String, bool?>{};
  final _ocupado = <String>{};

  static const _nomes = {
    'ko': 'Coreano', 'ja': 'Japonês', 'zh': 'Chinês', 'en': 'Inglês', 'pt': 'Português', 'es': 'Espanhol',
  };

  @override
  void initState() {
    super.initState();
    _atualizar();
  }

  Future<void> _atualizar() async {
    for (final c in _nomes.keys) {
      try {
        _baixados[c] = await Tradutor.modeloBaixado(c);
      } catch (_) {
        _baixados[c] = null; // ML Kit indisponível (ex.: PC)
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _alternar(String c) async {
    setState(() => _ocupado.add(c));
    try {
      if (_baixados[c] == true) {
        await Tradutor.apagarModelo(c);
      } else {
        await Tradutor.baixarModelo(c);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro: $e')));
    }
    _ocupado.remove(c);
    await _atualizar();
  }

  @override
  Widget build(BuildContext context) {
    final n = Processador.paralelo;
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        children: [
          const ListTile(
            title: Text('Idiomas no aparelho'),
            subtitle: Text('Cada idioma (~30 MB) é baixado uma vez; depois a tradução funciona sem internet.'),
          ),
          for (final e in _nomes.entries)
            ListTile(
              leading: Icon(_baixados[e.key] == true ? Icons.check_circle : Icons.cloud_download_outlined),
              title: Text(e.value),
              subtitle: Text(_baixados[e.key] == null
                  ? 'indisponível neste aparelho'
                  : (_baixados[e.key]! ? 'baixado' : 'não baixado')),
              trailing: _ocupado.contains(e.key)
                  ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                  : (_baixados[e.key] == null
                      ? null
                      : TextButton(
                          onPressed: () => _alternar(e.key),
                          child: Text(_baixados[e.key]! ? 'Remover' : 'Baixar'))),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.delete_sweep_outlined),
            title: const Text('Limpar cache de traduções'),
            onTap: () {
              processador.cacheTrad.limpar();
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cache limpo.')));
            },
          ),
          ListTile(
            leading: const Icon(Icons.speed),
            title: const Text('Desempenho'),
            subtitle: Text('$n página(s) processadas em paralelo · OCR e tradução no aparelho '
                '(ML Kit) · texto desenhado na GPU · idiomas: ${idiomas.keys.join(', ')}'),
          ),
        ],
      ),
    );
  }
}
