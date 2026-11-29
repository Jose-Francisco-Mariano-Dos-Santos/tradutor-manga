import 'package:material_ui/material_ui.dart';

import '../dados/preferencias.dart';
import '../servicos/processador.dart';
import '../servicos/traducao/deepl.dart';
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

  Preferencias get _prefs => _proc.prefs;

  List<Widget> _secaoTradutor() {
    final ids = [..._prefs.cadeia, ...motoresOnline.keys.where((id) => !_prefs.cadeia.contains(id))];
    return [
      const ListTile(
        title: Text('Tradutor'),
        subtitle: Text('Os ligados são usados na ordem abaixo. Se um falhar (sem internet, cota, chave), '
            'as falas passam para o próximo. O do aparelho fica sempre por último.'),
      ),
      for (final id in ids) _itemMotor(id),
      ListTile(
        leading: const Icon(Icons.phone_android),
        title: Text(infoMlKit.nome),
        subtitle: const Text('Sempre ligado (reserva offline)'),
      ),
    ];
  }

  Widget _itemMotor(String id) {
    final info = motoresOnline[id]!;
    final i = _prefs.cadeia.indexOf(id);
    return ListTile(
      key: ValueKey('motor-$id'),
      leading: Switch(value: i >= 0, onChanged: (v) => _ligar(id, v)),
      title: Text(i >= 0 ? '${i + 1}. ${info.nome}' : info.nome),
      subtitle: Text(info.descricao),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (i > 0)
          IconButton(
            icon: const Icon(Icons.arrow_upward),
            tooltip: 'Usar antes',
            onPressed: () => setState(() => _prefs.subir(id)),
          ),
        IconButton(icon: const Icon(Icons.key_outlined), tooltip: 'Chave e teste', onPressed: () => _editar(id)),
      ]),
    );
  }

  Future<void> _ligar(String id, bool ligado) async {
    if (ligado && motoresOnline[id]!.chaveObrigatoria && (await _prefs.chave(id)).isEmpty) {
      if (!await _editar(id) || (await _prefs.chave(id)).isEmpty) return;
    }
    setState(() => _prefs.ligar(id, ligado));
  }

  /// true = salvou.
  Future<bool> _editar(String id) async {
    final chave = await _prefs.chave(id);
    if (!mounted) return false;
    final ok = await showDialog<bool>(context: context, builder: (_) => _DialogoMotor(_prefs, id, chave));
    if (mounted) setState(() {});
    return ok ?? false;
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
          ..._secaoTradutor(),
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
            subtitle: Text('${_proc.paralelo} página(s) processadas em paralelo · OCR no aparelho (ML Kit) · '
                'tradução: ${nomeMotor(_proc.prefs.padrao)} · texto desenhado na GPU'),
          ),
        ],
      ),
    );
  }
}

/// Chave (vai para o cofre do aparelho), modelo/região/servidor e "Testar".
class _DialogoMotor extends StatefulWidget {
  final Preferencias prefs;
  final String id, chaveAtual;
  const _DialogoMotor(this.prefs, this.id, this.chaveAtual);
  @override
  State<_DialogoMotor> createState() => _DialogoMotorState();
}

class _DialogoMotorState extends State<_DialogoMotor> {
  late final info = motoresOnline[widget.id]!;
  late final _chave = TextEditingController(text: widget.chaveAtual);
  late final _extra = TextEditingController(text: widget.prefs.extra(widget.id));
  var _ver = false, _testando = false;
  String? _resultado;

  Future<void> _testar() async {
    setState(() {
      _testando = true;
      _resultado = null;
    });
    final m = widget.prefs.criar(widget.id, 'en', 'pt', _chave.text, extra: _extra.text);
    String r;
    try {
      final t = (await m.traduzirLote(['Hello! How are you?'])).first;
      r = t.isEmpty ? 'Respondeu, mas sem tradução.' : 'Funcionou: "$t"';
      if (m is MotorDeepl) {
        final (usados, limite) = await m.uso();
        r += '\nUsado no mês: $usados de $limite caracteres.';
      }
    } catch (e) {
      r = 'Falhou: ${mensagemDeErro(e)}';
    } finally {
      await m.fechar();
    }
    if (mounted) {
      setState(() {
        _testando = false;
        _resultado = r;
      });
    }
  }

  Future<void> _salvar() async {
    await widget.prefs.guardarChave(widget.id, _chave.text);
    if (info.rotuloExtra != null) widget.prefs.mudarExtra(widget.id, _extra.text);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(info.nome),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${info.descricao}\nChave grátis em: ${info.site}'),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('campo-chave'),
            controller: _chave,
            obscureText: !_ver,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: info.chaveObrigatoria ? 'Chave da API' : 'Chave da API (opcional)',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(_ver ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _ver = !_ver),
              ),
            ),
          ),
          if (info.rotuloExtra != null) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _extra,
              autocorrect: false,
              decoration: InputDecoration(labelText: info.rotuloExtra, border: const OutlineInputBorder()),
            ),
          ],
          const SizedBox(height: 8),
          const Text('A chave fica só no cofre do aparelho (nunca nos capítulos nem no .cbz).',
              style: TextStyle(fontSize: 12)),
          if (_testando) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          if (_resultado != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_resultado!)),
        ]),
      ),
      actions: [
        TextButton(onPressed: _testando ? null : _testar, child: const Text('Testar')),
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
        FilledButton(onPressed: _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
