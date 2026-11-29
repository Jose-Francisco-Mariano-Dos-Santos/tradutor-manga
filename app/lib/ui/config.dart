import 'package:material_ui/material_ui.dart';

import '../dados/preferencias.dart';
import '../dados/seguranca.dart';
import '../servicos/bloqueio.dart';
import '../servicos/processador.dart';
import '../servicos/traducao/deepl.dart';
import '../servicos/tradutor.dart';
import 'aparencia.dart';
import 'logo.dart';
import 'tema.dart';

/// Idiomas que o app usa (origens + destinos) e seus nomes na tela.
const nomesIdiomas = {
  'ko': 'Coreano', 'ja': 'Japonês', 'zh': 'Chinês', 'en': 'Inglês', 'pt': 'Português', 'es': 'Espanhol',
};

class Configuracoes extends StatefulWidget {
  final GerenciadorModelos? modelos; // injetável nos testes
  final Processador? proc;
  final Bloqueio? bloq; // injetável nos testes
  const Configuracoes({super.key, this.modelos, this.proc, this.bloq});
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
  Bloqueio get _bl => widget.bloq ?? bloqueio;
  bool? _temBiometria;

  void _aviso(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// Campos de senha num diálogo; devolve os valores (null = cancelou).
  Future<List<String>?> _pedirSenhas(String titulo, List<String> rotulos, {String? aviso}) {
    final cs = [for (final _ in rotulos) TextEditingController()];
    return showDialog<List<String>>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(titulo),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (aviso != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(aviso)),
            for (var i = 0; i < rotulos.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  key: ValueKey('senha-$i'),
                  controller: cs[i],
                  obscureText: true,
                  keyboardType: TextInputType.visiblePassword,
                  decoration: InputDecoration(labelText: rotulos[i], border: const OutlineInputBorder()),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, [for (final c in cs) c.text]), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _criarSenha() async {
    final r = await _pedirSenhas('Criar senha', ['Senha (PIN ou texto)', 'Repita a senha'],
        aviso: 'Se esquecer a senha, a única saída é apagar os dados do app '
            '(Configurações do Android › Apps › Tradutor › Apagar dados): os capítulos se perdem.');
    if (r == null) return;
    final p = Seguranca.problema(r[0]);
    if (p != null || r[0] != r[1]) {
      _aviso(p != null ? 'Senha: $p.' : 'As duas senhas não são iguais.');
      return;
    }
    await _bl.ligar(r[0]);
    if (mounted) {
      setState(() {});
      _aviso('Senha criada.');
    }
  }

  Future<void> _trocarSenha() async {
    final r = await _pedirSenhas('Trocar senha', ['Senha atual', 'Nova senha', 'Repita a nova senha']);
    if (r == null) return;
    final p = Seguranca.problema(r[1]);
    if (p != null || r[1] != r[2]) {
      _aviso(p != null ? 'Nova senha: $p.' : 'As duas senhas novas não são iguais.');
      return;
    }
    final ok = await _bl.trocar(r[0], r[1]);
    if (mounted) _aviso(ok ? 'Senha trocada.' : 'Senha atual errada.');
  }

  Future<void> _tirarSenha() async {
    final r = await _pedirSenhas('Tirar a senha', ['Senha atual']);
    if (r == null) return;
    final ok = await _bl.desligar(r[0]);
    if (mounted) {
      setState(() {});
      _aviso(ok ? 'O app não pede mais senha.' : 'Senha errada.');
    }
  }

  List<Widget> _secaoSenha() {
    if (!_bl.pronto) return const [];
    final s = _bl.seg;
    if (s.ativa && _temBiometria == null) {
      _bl.biometria.disponivel().then((v) {
        if (mounted) setState(() => _temBiometria = v);
      });
    }
    return [
      const ListTile(title: Text('Senha do app'), subtitle: Text('Pede a senha ao abrir e ao voltar para o app.')),
      if (!s.ativa)
        ListTile(
          key: const ValueKey('criar-senha'),
          leading: const Icon(Icons.lock_outline),
          title: const Text('Criar senha'),
          onTap: _criarSenha,
        )
      else ...[
        ListTile(leading: const Icon(Icons.password), title: const Text('Trocar senha'), onTap: _trocarSenha),
        ListTile(leading: const Icon(Icons.lock_open), title: const Text('Tirar a senha'), onTap: _tirarSenha),
        ListTile(
          leading: const Icon(Icons.timer_outlined),
          title: const Text('Pedir de novo ao voltar'),
          trailing: DropdownButton<int>(
            value: opcoesMinutos.containsKey(s.minutos) ? s.minutos : 0,
            items: [for (final e in opcoesMinutos.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) async {
              await _bl.configurar(minutos: v);
              if (mounted) setState(() {});
            },
          ),
        ),
        if (_temBiometria == true)
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint),
            title: const Text('Desbloquear com a digital'),
            value: s.biometria,
            onChanged: (v) async {
              // confirma que a digital funciona antes de ligar
              if (v && !await _bl.biometria.autenticar()) return;
              await _bl.configurar(biometria: v);
              if (mounted) setState(() {});
            },
          ),
        SwitchListTile(
          secondary: const Icon(Icons.visibility_off_outlined),
          title: const Text('Esconder nos apps recentes'),
          subtitle: const Text('Também impede capturas de tela do app.'),
          value: s.ocultar,
          onChanged: (v) async {
            await _bl.configurar(ocultar: v);
            if (mounted) setState(() {});
          },
        ),
      ],
    ];
  }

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
    final pal = aparencia.atual;
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const _Cabecalho(Icons.palette_outlined, 'Aparência'),
          ListTile(
            key: const ValueKey('abrir-aparencia'),
            leading: CircleAvatar(backgroundColor: context.cores.primary, radius: 14),
            title: const Text('Tema e cores'),
            subtitle: Text('${pal.base.nome}${pal.personalizada ? ' (personalizado)' : ''} · '
                '${pal.grade ? 'biblioteca em grade' : 'biblioteca em lista'}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const TelaAparencia())),
          ),
          const _Cabecalho(Icons.translate, 'Tradução'),
          const ListTile(
            title: Text('Idiomas no aparelho'),
            subtitle: Text('Cada idioma (~30 MB) é baixado uma vez; depois a tradução funciona sem internet.'),
          ),
          for (final c in nomesIdiomas.keys) _item(c),
          const Divider(indent: 16, endIndent: 16),
          ..._secaoTradutor(),
          if (_bl.pronto) const _Cabecalho(Icons.lock_outline, 'Segurança'),
          ..._secaoSenha(),
          const _Cabecalho(Icons.storage_outlined, 'Armazenamento e desempenho'),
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
          const _Cabecalho(Icons.info_outline, 'Sobre'),
          ListTile(
            leading: const LogoAnimado(tamanho: 40, voltas: 1),
            title: const Text('Tradutor de Mangá'),
            subtitle: const Text('Licenças e créditos (fontes, bibliotecas)'),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Tradutor de Mangá',
              applicationIcon: const Padding(padding: EdgeInsets.all(12), child: LogoAnimado(tamanho: 96)),
              applicationLegalese: 'OCR e tradução no aparelho; tradutores online opcionais.',
            ),
          ),
        ],
      ),
    );
  }
}

/// Título de seção com ícone, na cor de destaque.
class _Cabecalho extends StatelessWidget {
  final IconData icone;
  final String texto;
  const _Cabecalho(this.icone, this.texto);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
        child: Row(children: [
          Icon(icone, size: 18, color: context.cores.primary),
          const SizedBox(width: 8),
          Text(texto, style: context.textos.titleSmall?.copyWith(color: context.cores.primary, fontWeight: FontWeight.w600)),
        ]),
      );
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
