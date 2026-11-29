import 'package:material_ui/material_ui.dart';

import 'package:share_plus/share_plus.dart';

import '../dados/biblioteca.dart';
import '../dados/indice.dart';
import '../dados/pacote.dart';
import '../nucleo/motor.dart';
import '../nucleo/texto.dart';
import '../servicos/arquivos.dart';
import '../servicos/bloqueio.dart';
import '../servicos/compartilhar/servidor.dart';
import '../servicos/processador.dart';
import '../servicos/traducao/motor.dart';
import 'biblioteca/grade.dart';
import 'biblioteca/lixeira.dart';
import 'biblioteca/pasta.dart';
import 'compartilhar.dart';
import 'leitor.dart';
import 'logo.dart';
import 'tema.dart';

const estilos = {'auto': 'Automático (igual ao original)', 'maiusculas': 'TUDO MAIÚSCULO', 'normal': 'Normal'};
const modosSfx = {
  'auto': 'Automático (dicionário; o resto fica original)',
  'traduzir': 'Traduzir tudo',
  'manter': 'Nunca mexer no desenho',
};

/// Biblioteca: pastas e capítulos da pasta [pasta] (null = início), em grade
/// ou lista, busca e seleção (segurar o dedo) para apagar, mover, favoritar e
/// compartilhar sem abrir o capítulo. [somenteFavoritos]: a aba Favoritos.
class Inicio extends StatefulWidget {
  final String? pasta;
  final bool somenteFavoritos;
  final Processador? proc; // injetável nos testes
  const Inicio({super.key, this.pasta, this.proc, this.somenteFavoritos = false});
  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  Processador get p => widget.proc ?? processador;
  final _selCaps = <String>{}, _selPastas = <String>{};
  bool _buscando = false;
  String _busca = '';
  bool get _soFavoritos => widget.somenteFavoritos;

  bool get _selecionando => _selCaps.isNotEmpty || _selPastas.isNotEmpty;

  void _alternarCap(String n) => setState(() => _selCaps.contains(n) ? _selCaps.remove(n) : _selCaps.add(n));
  void _alternarPasta(String id) => setState(() => _selPastas.contains(id) ? _selPastas.remove(id) : _selPastas.add(id));
  void _limparSelecao() => setState(() {
        _selCaps.clear();
        _selPastas.clear();
      });

  /// O que aparece agora: (pastas, capítulos).
  (List<Pasta>, List<Capitulo>) _itens() {
    final i = p.bib.indice;
    final q = _busca.trim().toLowerCase();
    if (q.isNotEmpty) {
      return (
        [if (!_soFavoritos) for (final x in i.pastas.values) if (x.nome.toLowerCase().contains(q)) x],
        [
          for (final c in p.bib.ordenados(todas: true))
            if (c.nome.toLowerCase().contains(q) && (!_soFavoritos || i.favorito(c.nome))) c
        ],
      );
    }
    if (_soFavoritos) return (<Pasta>[], [for (final c in p.bib.ordenados(todas: true)) if (i.favorito(c.nome)) c]);
    if (widget.pasta != null && !i.pastas.containsKey(widget.pasta)) return (<Pasta>[], <Capitulo>[]); // pasta apagada
    return (i.subpastas(widget.pasta), p.bib.ordenados(pasta: widget.pasta));
  }

  void _abrirPasta(Pasta x) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => Inicio(pasta: x.id, proc: widget.proc)));
  void _abrirCapitulo(Capitulo c) => Navigator.push(context, MaterialPageRoute(builder: (_) => Leitor(c.nome)));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([p, aparencia]),
      builder: (context, _) {
        final (pastas, caps) = _itens();
        // seleção de algo que sumiu (apagado em outra tela) não conta
        _selCaps.retainWhere((n) => caps.any((c) => c.nome == n));
        _selPastas.retainWhere((id) => pastas.any((x) => x.id == id));
        final vazio = pastas.isEmpty && caps.isEmpty;
        return PopScope(
          canPop: !_selecionando,
          onPopInvokedWithResult: (feito, _) {
            if (!feito) _limparSelecao();
          },
          child: Scaffold(
            appBar: _selecionando ? _barraSelecao(pastas, caps) : _barra(),
            floatingActionButton: _selecionando || _soFavoritos || (vazio && _busca.isEmpty)
                ? null
                : FloatingActionButton.extended(
                    onPressed: () => _novo(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Novo capítulo'),
                  ),
            body: CustomScrollView(slivers: [
              if (p.aviso != null)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                  sliver: SliverToBoxAdapter(
                    child: Card(
                      color: context.cores.surfaceContainerHigh,
                      child: ListTile(leading: Icon(Icons.info_outline, color: context.cores.primary), title: Text(p.aviso!)),
                    ),
                  ),
                ),
              if (vazio)
                SliverFillRemaining(hasScrollBody: false, child: _vazio())
              else if (aparencia.atual.grade)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 170, mainAxisSpacing: 14, crossAxisSpacing: 12, childAspectRatio: 0.54),
                    delegate: SliverChildListDelegate([
                      for (final x in pastas)
                        CapaPasta(x, p.bib.capaDaPasta(x),
                            capitulos: p.bib.indice.capitulosEm(x.id).length,
                            subpastas: p.bib.indice.subpastas(x.id).length,
                            selecionado: _selPastas.contains(x.id),
                            selecionando: _selecionando,
                            aoTocar: () => _selecionando ? _alternarPasta(x.id) : _abrirPasta(x),
                            aoSegurar: () => _alternarPasta(x.id)),
                      for (final c in caps)
                        CapaCapitulo(c, p.bib.capaDoCapitulo(c),
                            favorito: p.bib.indice.favorito(c.nome),
                            selecionado: _selCaps.contains(c.nome),
                            selecionando: _selecionando,
                            aoTocar: () => _selecionando ? _alternarCap(c.nome) : _abrirCapitulo(c),
                            aoSegurar: () => _alternarCap(c.nome)),
                    ]),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                  sliver: SliverList.list(children: [
                    for (final x in pastas)
                      LinhaPasta(x, p.bib.capaDaPasta(x),
                          capitulos: p.bib.indice.capitulosEm(x.id).length,
                          subpastas: p.bib.indice.subpastas(x.id).length,
                          selecionado: _selPastas.contains(x.id),
                          selecionando: _selecionando,
                          aoTocar: () => _selecionando ? _alternarPasta(x.id) : _abrirPasta(x),
                          aoSegurar: () => _alternarPasta(x.id)),
                    for (final c in caps)
                      LinhaCapitulo(c, p.bib.capaDoCapitulo(c),
                          favorito: p.bib.indice.favorito(c.nome),
                          selecionado: _selCaps.contains(c.nome),
                          selecionando: _selecionando,
                          aoTocar: () => _selecionando ? _alternarCap(c.nome) : _abrirCapitulo(c),
                          aoSegurar: () => _alternarCap(c.nome)),
                  ]),
                ),
            ]),
          ),
        );
      },
    );
  }

  /// Estado vazio que ensina: diz o que fazer e oferece o botão.
  Widget _vazio() {
    final apagada = widget.pasta != null && !p.bib.indice.pastas.containsKey(widget.pasta);
    final (titulo, texto) = _busca.isNotEmpty
        ? ('Nada encontrado', 'Nenhum capítulo ou pasta com "$_busca".')
        : _soFavoritos
            ? ('Nenhum favorito ainda', 'Segure o dedo num capítulo e toque na estrela.')
            : apagada
                ? ('Pasta apagada', 'Esta pasta foi para a lixeira.')
                : widget.pasta != null
                    ? ('Pasta vazia', 'Adicione um capítulo aqui ou mova capítulos para esta pasta.')
                    : ('Sua biblioteca está vazia', 'Escolha as páginas de um capítulo (imagens, .zip, .cbz, .pdf, .epub '
                        'ou .tar) e o app lê, apaga e traduz o texto.');
    final inicio = _busca.isEmpty && !_soFavoritos && !apagada;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (inicio) const LogoAnimado(tamanho: 140) else Icon(_soFavoritos ? Icons.star_outline : Icons.search_off, size: 56),
        const SizedBox(height: 20),
        Text(titulo, style: context.textos.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(texto,
            textAlign: TextAlign.center, style: context.textos.bodyMedium?.copyWith(color: context.cores.onSurface.withValues(alpha: .7))),
        if (inicio) ...[
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: () => _novo(context), icon: const Icon(Icons.add), label: const Text('Adicionar capítulo')),
          if (widget.pasta == null) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => _acao('receber'),
              icon: const Icon(Icons.wifi),
              label: const Text('Receber de outro aparelho'),
            ),
          ],
        ],
      ]),
    );
  }

  PreferredSizeWidget _barra() {
    final caminho = p.bib.indice.caminho(widget.pasta);
    final grade = aparencia.atual.grade;
    return AppBar(
      title: _buscando
          ? TextField(
              key: const ValueKey('busca'),
              autofocus: true,
              decoration: const InputDecoration(
                  hintText: 'Buscar capítulos e pastas', border: InputBorder.none, filled: false),
              onChanged: (v) => setState(() => _busca = v),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_soFavoritos ? 'Favoritos' : (caminho.isEmpty ? 'Biblioteca' : caminho.last.nome),
                  overflow: TextOverflow.ellipsis),
              if (caminho.isNotEmpty && !_soFavoritos)
                Text(['Biblioteca', ...caminho.map((x) => x.nome)].join(' › '),
                    style: context.textos.bodySmall, overflow: TextOverflow.ellipsis),
            ]),
      actions: [
        IconButton(
          icon: Icon(_buscando ? Icons.close : Icons.search),
          tooltip: _buscando ? 'Fechar busca' : 'Buscar',
          onPressed: () => setState(() {
            _buscando = !_buscando;
            _busca = '';
          }),
        ),
        IconButton(
          icon: Icon(grade ? Icons.view_agenda_outlined : Icons.grid_view),
          tooltip: grade ? 'Ver em lista' : 'Ver em grade',
          onPressed: () => aparencia.mudar((a) => a.grade = !grade),
        ),
        if (!_soFavoritos)
          PopupMenuButton<String>(
            tooltip: 'Mais',
            onSelected: _acao,
            itemBuilder: (_) => [
              _item('pasta', Icons.create_new_folder_outlined, 'Nova pasta'),
              if (widget.pasta != null) _item('editar', Icons.edit_outlined, 'Editar esta pasta'),
              _item('ordem', Icons.sort, 'Ordenar…'),
              const PopupMenuDivider(),
              _item('receber', Icons.download_outlined, 'Receber por link'),
              _item('link', Icons.wifi, widget.pasta == null ? 'Compartilhar tudo por link' : 'Compartilhar esta pasta por link'),
              const PopupMenuDivider(),
              _item('lixeira', Icons.delete_outline, 'Lixeira'),
              _item('todos', Icons.delete_sweep_outlined, 'Apagar todos…'),
            ],
          ),
      ],
    );
  }

  PopupMenuItem<String> _item(String v, IconData i, String t) =>
      PopupMenuItem(
          value: v,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(i, size: 20),
            const SizedBox(width: 12),
            Flexible(child: Text(t, overflow: TextOverflow.ellipsis)),
          ]));

  PreferredSizeWidget _barraSelecao(List<Pasta> pastas, List<Capitulo> caps) {
    final n = _selCaps.length + _selPastas.length;
    final todosFav = _selCaps.isNotEmpty && _selCaps.every(p.bib.indice.favorito);
    return AppBar(
      leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cancelar seleção', onPressed: _limparSelecao),
      title: Text('$n selecionado${n == 1 ? '' : 's'}'),
      actions: [
        IconButton(
          icon: const Icon(Icons.select_all),
          tooltip: 'Selecionar tudo',
          onPressed: () => setState(() {
            _selCaps.addAll(caps.map((c) => c.nome));
            _selPastas.addAll(pastas.map((x) => x.id));
          }),
        ),
        if (_selCaps.isNotEmpty)
          IconButton(
            icon: Icon(todosFav ? Icons.star : Icons.star_border),
            tooltip: todosFav ? 'Tirar dos favoritos' : 'Favoritar',
            onPressed: () => p.favoritar({..._selCaps}, !todosFav),
          ),
        IconButton(icon: const Icon(Icons.drive_file_move_outline), tooltip: 'Mover', onPressed: _mover),
        IconButton(icon: const Icon(Icons.share_outlined), tooltip: 'Compartilhar', onPressed: _compartilhar),
        IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Apagar', onPressed: _apagarSelecao),
      ],
    );
  }

  void _avisar(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<bool> _confirmar(String titulo, String texto, String botao) async =>
      await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(titulo),
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(botao)),
          ],
        ),
      ) ==
      true;

  Future<void> _apagarSelecao() async {
    final dentro = {for (final id in _selPastas) ...p.bib.indice.capitulosEm(id)}.length;
    final partes = [
      if (_selCaps.isNotEmpty) '${_selCaps.length} capítulo(s)',
      if (_selPastas.isNotEmpty) '${_selPastas.length} pasta(s) com $dentro capítulo(s)',
    ];
    if (!await _confirmar('Apagar?', '${partes.join(' e ')} vão para a lixeira (ficam $diasNaLixeira dias).', 'Apagar')) {
      return;
    }
    p.paraLixeira(capitulos: {..._selCaps}, pastas: {..._selPastas});
    _limparSelecao();
    if (mounted) _avisar('Movido para a lixeira.');
  }

  Future<void> _mover() async {
    final destino = await escolherDestino(context, p.bib.indice, _selPastas);
    if (destino == null || !mounted) return;
    try {
      p.organizar((i) => i.mover(capitulos: {..._selCaps}, pastasIds: {..._selPastas}, destino: destino.isEmpty ? null : destino));
      _limparSelecao();
    } on StateError catch (e) {
      _avisar(e.message);
    }
  }

  Future<void> _compartilhar() async {
    final modo = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.wifi),
            title: const Text('Link na Wi-Fi'),
            subtitle: const Text('QR code; o outro app recebe com pastas e favoritos'),
            onTap: () => Navigator.pop(ctx, 'link'),
          ),
          ListTile(
            leading: const Icon(Icons.inventory_2_outlined),
            title: const Text('Arquivo do app'),
            subtitle: const Text('.cbz com os originais: o outro app importa pronto (cerca de 2× maior)'),
            onTap: () => Navigator.pop(ctx, 'pacote'),
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Só as páginas traduzidas'),
            subtitle: const Text('.cbz menor, para qualquer leitor'),
            onTap: () => Navigator.pop(ctx, 'simples'),
          ),
        ]),
      ),
    );
    if (modo == null || !mounted) return;
    if (modo == 'link') {
      final i = p.bib.indice;
      final n = _selCaps.length + _selPastas.length;
      final titulo = n == 1
          ? (_selPastas.isNotEmpty ? i.pastas[_selPastas.first]!.nome : _selCaps.first)
          : '$n capítulos e pastas';
      final escopo = Escopo(capitulos: {..._selCaps}, pastas: {..._selPastas});
      _limparSelecao();
      await Navigator.push(
          context, MaterialPageRoute(builder: (_) => TelaLink(escopo: escopo, titulo: titulo, proc: widget.proc)));
      return;
    }
    final pacote = modo == 'pacote';
    _avisar('Preparando os arquivos…');
    final arquivos = <XFile>[];
    for (final id in _selPastas) {
      arquivos.add(XFile((await p.exportarPasta(id, pacote: pacote)).path));
    }
    for (final n in _selCaps) {
      final c = p.bib.capitulo(n);
      if (c != null) arquivos.add(XFile((await p.exportar(c, pacote: pacote)).path));
    }
    if (!mounted || arquivos.isEmpty) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await bloqueio.semBloquear(() => SharePlus.instance.share(ShareParams(files: arquivos)));
  }

  Future<void> _acao(String a) async {
    switch (a) {
      case 'pasta':
        final r = await showDialog<EdicaoPasta>(context: context, builder: (_) => const DialogoPasta());
        if (r == null) return;
        final nova = p.bib.indice.criarPasta(r.nome, paiId: widget.pasta, cor: r.cor);
        if (r.capa != null && r.capa!.isNotEmpty) p.bib.definirCapa(nova, r.capa);
        p.organizar((_) {});
      case 'editar':
        final pasta = p.bib.indice.pastas[widget.pasta]!;
        final r = await showDialog<EdicaoPasta>(context: context, builder: (_) => DialogoPasta(pasta: pasta));
        if (r == null) return;
        if (r.capa != null) p.bib.definirCapa(pasta, r.capa!.isEmpty ? null : r.capa);
        p.organizar((i) => i.editarPasta(pasta.id, nome: r.nome, cor: r.cor));
      case 'ordem':
        final modo = await showDialog<String>(
          context: context,
          builder: (_) => SimpleDialog(title: const Text('Ordenar capítulos'), children: [
            for (final e in ordens.entries)
              ListTile(
                title: Text(e.value),
                trailing: p.bib.ordem == e.key ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, e.key),
              ),
          ]),
        );
        if (modo != null) p.mudarOrdem(modo);
      case 'receber':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => TelaReceber(proc: widget.proc)));
      case 'link':
        final pasta = widget.pasta;
        await Navigator.push(
            context,
            MaterialPageRoute(
                builder: (_) => TelaLink(
                    escopo: pasta == null ? const Escopo(tudo: true) : Escopo(pastas: {pasta}),
                    titulo: pasta == null ? 'Biblioteca' : p.bib.indice.pastas[pasta]!.nome,
                    proc: widget.proc)));
      case 'lixeira':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => Lixeira(proc: widget.proc)));
      case 'todos':
        final (pastas, caps) = _itens();
        if (pastas.isEmpty && caps.isEmpty) return;
        final onde = widget.pasta == null ? 'da biblioteca' : 'desta pasta';
        if (!await _confirmar('Apagar todos?', 'Todos os capítulos e pastas $onde vão para a lixeira '
            '(ficam $diasNaLixeira dias).', 'Apagar todos')) {
          return;
        }
        p.paraLixeira(capitulos: caps.map((c) => c.nome), pastas: pastas.map((x) => x.id));
    }
  }

  Future<void> _novo(BuildContext context) async {
    final cfg = await showModalBottomSheet<(Config, String, String)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _NovoCapitulo(p.bib.ultimaConfig()),
    );
    if (cfg == null || !context.mounted) return;
    var entradas = await escolherArquivos();
    if (entradas == null || !context.mounted) return;
    final aviso = ScaffoldMessenger.of(context);
    aviso.showSnackBar(const SnackBar(content: Text('Copiando as páginas...')));
    // pacotes do app (.cbz/.zip com tradutor.json) voltam prontos, sem traduzir
    final pacotes = [for (final e in entradas) if (e.caminho != null && await ehPacote(e.caminho!)) e];
    if (pacotes.isNotEmpty) {
      final r = ResultadoImportacao();
      for (final e in pacotes) {
        r.somar(await p.receberPacote(e.caminho!));
      }
      entradas = [for (final e in entradas) if (!pacotes.contains(e)) e];
      if (entradas.isEmpty) {
        await limparCopias(pacotes);
        aviso.hideCurrentSnackBar();
        aviso.showSnackBar(SnackBar(content: Text('Pacote: ${r.resumo()}'), duration: const Duration(seconds: 6)));
        return;
      }
      await limparCopias(pacotes);
    }
    Capitulo? cap;
    try {
      cap = await p.bib.importar(cfg.$2, entradas, cfg.$1, ordemPaginas: cfg.$3);
    } on FormatoNaoSuportado catch (e) {
      await limparCopias(entradas);
      aviso.hideCurrentSnackBar();
      aviso.showSnackBar(SnackBar(content: Text(e.mensagem), duration: const Duration(seconds: 8)));
      return;
    }
    await limparCopias(entradas);
    aviso.hideCurrentSnackBar();
    if (cap == null) {
      aviso.showSnackBar(const SnackBar(content: Text('Nenhuma imagem válida nos arquivos escolhidos.')));
      return;
    }
    final novo = cap;
    if (widget.pasta != null) p.organizar((i) => i.mover(capitulos: [novo.nome], destino: widget.pasta));
    p.enfileirar(novo);
    if (context.mounted) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => Leitor(novo.nome)));
    }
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

  Widget _campo(String rotulo, String valor, Map<String, String> opcoes, ValueChanged<String> mudar, {IconData? icone}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          initialValue: opcoes.containsKey(valor) ? valor : opcoes.keys.first,
          isExpanded: true,
          decoration: InputDecoration(labelText: rotulo, prefixIcon: icone == null ? null : Icon(icone)),
          items: [for (final e in opcoes.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => mudar(v!)),
        ),
      );

  Map<String, String> get _motores => {
        '': 'Padrão (${nomeMotor(processador.prefs.padrao)})',
        for (final id in processador.prefs.cadeia) id: nomeMotor(id),
        'mlkit': infoMlKit.nome,
      };

  @override
  Widget build(BuildContext context) {
    final resumo = [
      _motores[tradutor] ?? _motores.values.first,
      estilos[estilo]!.split(' (').first,
      if (sfx != 'auto') 'SFX: ${modosSfx[sfx]!.split(' (').first.toLowerCase()}',
    ].join(' · ');
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Novo capítulo', style: context.textos.titleLarge),
          const SizedBox(height: 16),
          // o essencial: de que língua para qual
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _campo('Idioma original', de, {for (final e in idiomas.entries) e.key: e.value.nome}, (v) => de = v)),
            const Padding(padding: EdgeInsets.fromLTRB(8, 16, 8, 0), child: Icon(Icons.arrow_forward)),
            Expanded(child: _campo('Traduzir para', para, destinos, (v) => para = v)),
          ]),
          TextField(
            controller: nome,
            decoration: const InputDecoration(labelText: 'Nome do capítulo (opcional)', prefixIcon: Icon(Icons.label_outline)),
          ),
          const SizedBox(height: 4),
          // o resto só aparece se a pessoa quiser mexer
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Mais opções'),
              subtitle: Text(resumo, maxLines: 1, overflow: TextOverflow.ellipsis),
              childrenPadding: const EdgeInsets.only(top: 8),
              children: [
                _campo('Tradutor', tradutor, _motores, (v) => tradutor = v, icone: Icons.translate),
                _campo('Estilo das letras', estilo, estilos, (v) => estilo = v, icone: Icons.text_fields),
                _campo('Onomatopeias e texto no desenho', sfx, modosSfx, (v) => sfx = v, icone: Icons.bolt_outlined),
                _campo('Ordem das páginas (imagens soltas)', ordemPaginas, ordensPaginas, (v) => ordemPaginas = v,
                    icone: Icons.format_list_numbered),
              ],
            ),
          ),
          const SizedBox(height: 8),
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
          const SizedBox(height: 4),
          Text('Imagens, .zip, .cbz, .pdf, .epub ou .tar. Pacote do app (.cbz) volta pronto, sem traduzir de novo.',
              textAlign: TextAlign.center, style: context.textos.bodySmall),
        ],
      ),
    );
  }
}
