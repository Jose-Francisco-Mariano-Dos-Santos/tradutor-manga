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
import 'biblioteca/lixeira.dart';
import 'biblioteca/pasta.dart';
import 'compartilhar.dart';
import 'config.dart';
import 'leitor.dart';
import 'perfil.dart';

const estilos = {'auto': 'Automático (igual ao original)', 'maiusculas': 'TUDO MAIÚSCULO', 'normal': 'Normal'};
const modosSfx = {
  'auto': 'Automático (dicionário; o resto fica original)',
  'traduzir': 'Traduzir tudo',
  'manter': 'Nunca mexer no desenho',
};

/// Biblioteca: pastas e capítulos da pasta [pasta] (null = início), busca,
/// favoritos e seleção (segurar o dedo) para apagar, mover, favoritar e
/// compartilhar sem abrir o capítulo.
class Inicio extends StatefulWidget {
  final String? pasta;
  final Processador? proc; // injetável nos testes
  const Inicio({super.key, this.pasta, this.proc});
  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  Processador get p => widget.proc ?? processador;
  final _selCaps = <String>{}, _selPastas = <String>{};
  bool _buscando = false, _soFavoritos = false;
  String _busca = '';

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
        [for (final x in i.pastas.values) if (x.nome.toLowerCase().contains(q)) x],
        [for (final c in p.bib.ordenados(todas: true)) if (c.nome.toLowerCase().contains(q)) c],
      );
    }
    if (_soFavoritos) return (<Pasta>[], [for (final c in p.bib.ordenados(todas: true)) if (i.favorito(c.nome)) c]);
    if (widget.pasta != null && !i.pastas.containsKey(widget.pasta)) return (<Pasta>[], <Capitulo>[]); // pasta apagada
    return (i.subpastas(widget.pasta), p.bib.ordenados(pasta: widget.pasta));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final (pastas, caps) = _itens();
        // seleção de algo que sumiu (apagado em outra tela) não conta
        _selCaps.retainWhere((n) => caps.any((c) => c.nome == n));
        _selPastas.retainWhere((id) => pastas.any((x) => x.id == id));
        return PopScope(
          canPop: !_selecionando,
          onPopInvokedWithResult: (feito, _) {
            if (!feito) _limparSelecao();
          },
          child: Scaffold(
            appBar: _selecionando ? _barraSelecao(pastas, caps) : _barra(),
            floatingActionButton: _selecionando
                ? null
                : FloatingActionButton.extended(
                    onPressed: () => _novo(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Novo capítulo'),
                  ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              children: [
                if (p.aviso != null)
                  Card(child: ListTile(leading: const Icon(Icons.info_outline), title: Text(p.aviso!))),
                if (pastas.isEmpty && caps.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                        _busca.isNotEmpty
                            ? 'Nada com "$_busca".'
                            : _soFavoritos
                                ? 'Nenhum favorito ainda.\nSegure o dedo num capítulo e toque na estrela.'
                                : widget.pasta != null
                                    ? 'Pasta vazia.\nToque em "Novo capítulo" ou mova capítulos para cá.'
                                    : 'Nenhum capítulo ainda.\nToque em "Novo capítulo" e escolha as páginas '
                                        '(imagens, .zip, .cbz, .pdf, .epub ou .tar).',
                        textAlign: TextAlign.center),
                  ),
                for (final x in pastas)
                  _ItemPasta(p, x,
                      selecionado: _selPastas.contains(x.id),
                      selecionando: _selecionando,
                      aoTocar: () => _selecionando
                          ? _alternarPasta(x.id)
                          : Navigator.push(context, MaterialPageRoute(builder: (_) => Inicio(pasta: x.id, proc: widget.proc))),
                      aoSegurar: () => _alternarPasta(x.id)),
                for (final c in caps)
                  _ItemCapitulo(c,
                      favorito: p.bib.indice.favorito(c.nome),
                      selecionado: _selCaps.contains(c.nome),
                      selecionando: _selecionando,
                      aoTocar: () => _selecionando
                          ? _alternarCap(c.nome)
                          : Navigator.push(context, MaterialPageRoute(builder: (_) => Leitor(c.nome))),
                      aoSegurar: () => _alternarCap(c.nome)),
              ],
            ),
          ),
        );
      },
    );
  }

  PreferredSizeWidget _barra() {
    final caminho = p.bib.indice.caminho(widget.pasta);
    return AppBar(
      title: _buscando
          ? TextField(
              key: const ValueKey('busca'),
              autofocus: true,
              decoration: const InputDecoration(hintText: 'Buscar capítulos e pastas', border: InputBorder.none),
              onChanged: (v) => setState(() => _busca = v),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_soFavoritos ? 'Favoritos' : (caminho.isEmpty ? 'Tradutor de Mangá' : caminho.last.nome),
                  overflow: TextOverflow.ellipsis),
              if (caminho.isNotEmpty && !_soFavoritos)
                Text(['Biblioteca', ...caminho.map((x) => x.nome)].join(' › '),
                    style: Theme.of(context).textTheme.bodySmall, overflow: TextOverflow.ellipsis),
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
          icon: Icon(_soFavoritos ? Icons.star : Icons.star_border),
          tooltip: 'Favoritos',
          onPressed: () => setState(() => _soFavoritos = !_soFavoritos),
        ),
        PopupMenuButton<String>(
          tooltip: 'Mais',
          onSelected: _acao,
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'pasta', child: Text('Nova pasta')),
            if (widget.pasta != null) const PopupMenuItem(value: 'editar', child: Text('Editar esta pasta')),
            const PopupMenuItem(value: 'ordem', child: Text('Ordenar…')),
            const PopupMenuItem(value: 'receber', child: Text('Receber por link')),
            PopupMenuItem(
                value: 'link', child: Text(widget.pasta == null ? 'Compartilhar tudo por link' : 'Compartilhar esta pasta por link')),
            const PopupMenuItem(value: 'perfil', child: Text('Perfil e estatísticas')),
            const PopupMenuItem(value: 'lixeira', child: Text('Lixeira')),
            const PopupMenuItem(value: 'todos', child: Text('Apagar todos…')),
            const PopupMenuItem(value: 'config', child: Text('Configurações')),
          ],
        ),
      ],
    );
  }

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
      case 'perfil':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => TelaPerfil(proc: widget.proc)));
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
      case 'config':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => const Configuracoes()));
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

class _ItemPasta extends StatelessWidget {
  final Processador p;
  final Pasta x;
  final bool selecionado, selecionando;
  final VoidCallback aoTocar, aoSegurar;
  const _ItemPasta(this.p, this.x,
      {required this.selecionado, required this.selecionando, required this.aoTocar, required this.aoSegurar});

  @override
  Widget build(BuildContext context) {
    final capa = p.bib.capaDaPasta(x);
    final n = p.bib.indice.capitulosEm(x.id).length;
    final sub = p.bib.indice.subpastas(x.id).length;
    final icone = Icon(Icons.folder, color: Color(x.cor), size: 36);
    return Card(
      key: ValueKey('pasta-${x.id}'),
      color: selecionado ? Theme.of(context).colorScheme.primaryContainer : null,
      child: ListTile(
        leading: selecionando
            ? Icon(selecionado ? Icons.check_circle : Icons.radio_button_unchecked)
            : Container(
                width: 40,
                height: 56,
                decoration: BoxDecoration(border: Border(left: BorderSide(color: Color(x.cor), width: 4))),
                child: capa == null
                    ? icone
                    : Image.file(capa, cacheWidth: 120, fit: BoxFit.cover, errorBuilder: (_, _, _) => icone),
              ),
        title: Text(x.nome),
        subtitle: Text([
          '$n capítulo${n == 1 ? '' : 's'}',
          if (sub > 0) '$sub pasta${sub == 1 ? '' : 's'}',
        ].join(' · ')),
        trailing: Icon(Icons.chevron_right, color: Color(x.cor)),
        onTap: aoTocar,
        onLongPress: aoSegurar,
      ),
    );
  }
}

class _ItemCapitulo extends StatelessWidget {
  final Capitulo c;
  final bool favorito, selecionado, selecionando;
  final VoidCallback aoTocar, aoSegurar;
  const _ItemCapitulo(this.c,
      {required this.favorito,
      required this.selecionado,
      required this.selecionando,
      required this.aoTocar,
      required this.aoSegurar});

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
      key: ValueKey('cap-${c.nome}'),
      color: selecionado ? Theme.of(context).colorScheme.primaryContainer : null,
      child: ListTile(
        leading: Icon(selecionando
            ? (selecionado ? Icons.check_circle : Icons.radio_button_unchecked)
            : (c.alerta.isNotEmpty ? Icons.warning_amber : Icons.menu_book_outlined)),
        title: Row(children: [
          Expanded(child: Text(c.nome)),
          if (favorito) const Icon(Icons.star, size: 18, color: Colors.amber),
        ]),
        subtitle: c.ativo && total > 0
            ? Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(value: c.feitas / total),
              )
            : Text('${idiomas[c.cfg.origem]?.nome ?? c.cfg.origem} → ${destinos[c.cfg.destino] ?? c.cfg.destino}'),
        trailing: Text(info, style: TextStyle(color: cor)),
        onTap: aoTocar,
        onLongPress: aoSegurar,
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
