import 'package:material_ui/material_ui.dart';

import '../servicos/processador.dart';
import '../servicos/tradutor.dart';

/// Idiomas que o app usa (origens + destinos) e seus nomes na tela.
const nomesIdiomas = {
  'ko': 'Coreano', 'ja': 'Japonês', 'zh': 'Chinês', 'en': 'Inglês', 'pt': 'Português', 'es': 'Espanhol',
};

class Configuracoes extends StatefulWidget {
  final GerenciadorModelos? modelos; // injetável nos testes
  final Processador? proc;
  const Configuracoes({super.key, this.modelos, this.proc});
  @override
  State<Configuracoes> createState() => _ConfiguracoesState();
}

class _EstadoIdioma {
  bool? baixado; // null = ainda verificando ou erro
  String? erro;
  bool ocupado = false;
}

class _ConfiguracoesState extends State<Configuracoes> {
  late final GerenciadorModelos _modelos = widget.modelos ?? GerenciadorMlKit();
  Processador get _proc => widget.proc ?? processador;
  final _estado = {for (final c in nomesIdiomas.keys) c: _EstadoIdioma()};

  @override
  void initState() {
    super.initState();
    _atualizar();
  }

  Future<void> _atualizar() async {
    await Future.wait(nomesIdiomas.keys.map((c) async {
      final e = _estado[c]!;
      try {
        e.baixado = await _modelos.baixado(c);
        e.erro = null;
      } catch (err) {
        e.baixado = null;
        e.erro = mensagemDeErro(err);
      }
    }));
    if (mounted) setState(() {});
  }

  Future<void> _alternar(String c) async {
    final e = _estado[c]!;
    setState(() => e.ocupado = true);
    try {
      if (e.baixado == true) {
        await _modelos.apagar(c);
      } else if (!await _modelos.baixar(c)) {
        throw const ErroTraducao('o download não terminou; tente de novo');
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${nomesIdiomas[c]}: ${mensagemDeErro(err)}')));
      }
    }
    e.ocupado = false;
    await _atualizar();
  }

  Widget _item(String c) {
    final e = _estado[c]!;
    final embutido = modeloEmbutido(c);
    final String sub;
    Widget? acao;
    if (e.erro != null) {
      sub = 'erro: ${e.erro}';
      acao = TextButton(onPressed: _atualizar, child: const Text('Tentar de novo'));
    } else if (e.baixado == null) {
      sub = 'verificando...';
    } else if (embutido) {
      sub = 'já vem no aplicativo';
    } else {
      sub = e.baixado! ? 'baixado' : 'não baixado';
      acao = TextButton(onPressed: () => _alternar(c), child: Text(e.baixado! ? 'Remover' : 'Baixar'));
    }
    return ListTile(
      key: ValueKey('idioma-$c'),
      leading: Icon(e.erro != null
          ? Icons.error_outline
          : (e.baixado == true ? Icons.check_circle : Icons.cloud_download_outlined)),
      title: Text(nomesIdiomas[c]!),
      subtitle: Text(sub),
      trailing: e.ocupado
          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
          : acao,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        children: [
          const ListTile(
            title: Text('Idiomas no aparelho'),
            subtitle: Text('Cada idioma (~30 MB) é baixado uma vez; depois a tradução funciona sem internet.'),
          ),
          for (final c in nomesIdiomas.keys) _item(c),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.delete_sweep_outlined),
            title: const Text('Limpar cache de traduções'),
            onTap: () {
              _proc.cacheTrad.limpar();
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cache limpo.')));
            },
          ),
          ListTile(
            leading: const Icon(Icons.speed),
            title: const Text('Desempenho'),
            subtitle: Text('${_proc.paralelo} página(s) processadas em paralelo · OCR e tradução no aparelho '
                '(ML Kit) · texto desenhado na GPU'),
          ),
        ],
      ),
    );
  }
}
