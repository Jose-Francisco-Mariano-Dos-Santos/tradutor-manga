import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../dados/biblioteca.dart';
import '../dados/indice.dart';
import '../nucleo/texto.dart';
import '../servicos/bloqueio.dart';
import '../servicos/processador.dart';
import 'tema.dart';

const rotulos = {
  'falha_ocr': 'falha na leitura',
  'falha_traducao': 'falha na tradução (mostrando o original)',
};

/// Leitor: páginas uma embaixo da outra. Tocar na página esconde/mostra as
/// barras (tela cheia); embaixo, "página X de Y".
class Leitor extends StatefulWidget {
  final String nome;
  const Leitor(this.nome, {super.key});
  @override
  State<Leitor> createState() => _LeitorState();
}

class _LeitorState extends State<Leitor> {
  String get nome => widget.nome;
  final _rolagem = ScrollController();
  var _barras = true;
  var _pagina = 1;

  Capitulo? _cap() => processador.bib.capitulo(nome);

  @override
  void initState() {
    super.initState();
    _rolagem.addListener(_atualizarPagina);
  }

  @override
  void dispose() {
    _rolagem.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _alternarBarras() {
    setState(() => _barras = !_barras);
    SystemChrome.setEnabledSystemUIMode(_barras ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky);
  }

  /// Página no terço de cima da tela, pelas alturas conhecidas (dims).
  void _atualizarPagina() {
    final c = _cap();
    if (c == null || !_rolagem.hasClients) return;
    final larg = MediaQuery.sizeOf(context).width;
    final alvo = _rolagem.offset + _rolagem.position.viewportDimension / 3;
    var y = 0.0, n = 1;
    for (final (j, k) in c.chaves.indexed) {
      final d = c.dims[k];
      y += d == null ? larg * 1.4 : larg * d[1] / d[0];
      n = j + 1;
      if (y > alvo) break;
    }
    if (n != _pagina) setState(() => _pagina = n);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: processador,
      builder: (context, _) {
        final c = _cap();
        if (c == null) return const Scaffold(body: Center(child: Text('Capítulo apagado.')));
        final ks = c.chaves;
        // anterior/próximo: mesma pasta, mesma ordem da lista
        final todos = processador.bib.ordenados(pasta: processador.bib.indice.pastaDe(nome));
        final i = todos.indexWhere((x) => x.nome == nome);
        final ms = processador.msPorPagina;
        final barra = AppBar(
          title: Text(c.nome, overflow: TextOverflow.ellipsis),
          backgroundColor: context.cores.surface.withValues(alpha: .92),
          bottom: c.ativo
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(4),
                  child: LinearProgressIndicator(value: ks.isEmpty ? null : c.feitas / ks.length))
              : null,
          actions: [
            PopupMenuButton<String>(
              tooltip: 'Mais',
              onSelected: (a) => _acao(context, c, a),
              itemBuilder: (_) => [
                if (!c.ativo && c.falhas > 0) const PopupMenuItem(value: 'falhas', child: Text('Tentar de novo as falhas')),
                if (!c.ativo) const PopupMenuItem(value: 'tudo', child: Text('Refazer o capítulo todo')),
                if (!c.ativo) const PopupMenuItem(value: 'ordem', child: Text('Ordem das páginas…')),
                if (!c.ativo) const PopupMenuItem(value: 'idioma', child: Text('Idioma original…')),
                const PopupMenuItem(value: 'cbz', child: Text('Exportar .cbz')),
                const PopupMenuItem(value: 'apagar', child: Text('Apagar capítulo')),
              ],
            ),
          ],
        );
        final topo = MediaQuery.paddingOf(context).top + kToolbarHeight + (c.ativo ? 4 : 0);
        return Scaffold(
          body: Stack(children: [
            GestureDetector(
              onTap: _alternarBarras,
              child: CustomScrollView(
                controller: _rolagem,
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: _barras ? topo : 0)),
                  if (c.alerta.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Card(
                        key: const ValueKey('alerta'),
                        margin: const EdgeInsets.all(8),
                        color: context.extras.aviso.withValues(alpha: .15),
                        child: ListTile(
                          leading: Icon(Icons.warning_amber, color: context.extras.aviso),
                          title: Text(c.alerta),
                        ),
                      ),
                    ),
                  if (c.ativo)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(
                            'Traduzindo: ${c.feitas}/${ks.length} prontas'
                            '${ms == null ? '' : ' · ${(ms / 1000).toStringAsFixed(1)} s por página'}. '
                            'Pode ler enquanto termina.',
                            style: TextStyle(color: context.extras.aviso)),
                      ),
                    ),
                  SliverList.builder(
                    itemCount: ks.length,
                    itemBuilder: (context, j) => _Pagina(c, ks[j]),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 48),
                      child: Row(children: [
                        if (i > 0)
                          OutlinedButton.icon(
                              onPressed: () => Navigator.pushReplacement(
                                  context, MaterialPageRoute(builder: (_) => Leitor(todos[i - 1].nome))),
                              icon: const Icon(Icons.chevron_left),
                              label: const Text('Anterior')),
                        const Spacer(),
                        if (i >= 0 && i < todos.length - 1)
                          FilledButton.icon(
                              onPressed: () => Navigator.pushReplacement(
                                  context, MaterialPageRoute(builder: (_) => Leitor(todos[i + 1].nome))),
                              icon: const Icon(Icons.chevron_right),
                              label: const Text('Próximo')),
                      ]),
                    ),
                  ),
                ],
              ),
            ),
            // barra de cima: desliza para fora em tela cheia
            AnimatedSlide(
              offset: _barras ? Offset.zero : const Offset(0, -1),
              duration: const Duration(milliseconds: 200),
              child: SizedBox(height: topo, child: barra),
            ),
            // página X de Y
            if (ks.isNotEmpty)
              Positioned(
                left: 0,
                right: 0,
                bottom: 16,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _barras ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .65), borderRadius: BorderRadius.circular(20)),
                        child: Text('Página $_pagina de ${ks.length}', style: const TextStyle(color: Colors.white, fontSize: 13)),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }

  Future<void> _acao(BuildContext context, Capitulo c, String a) async {
    switch (a) {
      case 'falhas':
        processador.refazer(c, tudo: false);
      case 'tudo':
        processador.refazer(c, tudo: true);
      case 'ordem':
        final modo = await showDialog<String>(
          context: context,
          builder: (_) => SimpleDialog(
            title: const Text('Ordem das páginas'),
            children: [
              for (final e in ordensPaginas.entries)
                ListTile(
                  title: Text(e.value),
                  subtitle: e.key == 'auto' ? const Text('nome se tiver número; senão hora do download') : null,
                  trailing: c.ordemPaginas == e.key ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(context, e.key),
                ),
            ],
          ),
        );
        if (modo == null || !context.mounted) return;
        final aviso = ScaffoldMessenger.of(context);
        try {
          final usado = processador.reordenarPaginas(c, modo);
          aviso.showSnackBar(SnackBar(content: Text('Páginas em ordem: ${ordensPaginas[usado] ?? usado}')));
        } on StateError catch (e) {
          aviso.showSnackBar(SnackBar(content: Text(e.message)));
        }
      case 'idioma':
        final novo = await showDialog<String>(
          context: context,
          builder: (_) => SimpleDialog(
            title: const Text('Idioma original'),
            children: [
              for (final e in idiomas.entries)
                ListTile(
                  title: Text(e.value.nome),
                  trailing: c.cfg.origem == e.key ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(context, e.key),
                ),
            ],
          ),
        );
        if (novo == null || novo == c.cfg.origem || !context.mounted) return;
        try {
          processador.mudarIdioma(c, novo);
        } on StateError catch (e) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
        }
      case 'cbz':
        final f = await processador.exportar(c);
        await bloqueio.semBloquear(() => SharePlus.instance.share(ShareParams(files: [XFile(f.path)])));
      case 'apagar':
        final ok = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Apagar capítulo?'),
            content: Text('"${c.nome}" vai para a lixeira (fica $diasNaLixeira dias; dá para restaurar).'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apagar')),
            ],
          ),
        );
        if (ok == true) {
          processador.paraLixeira(capitulos: [c.nome]);
          if (context.mounted) Navigator.pop(context);
        }
    }
  }
}

class _Pagina extends StatelessWidget {
  final Capitulo c;
  final String k;
  const _Pagina(this.c, this.k);

  @override
  Widget build(BuildContext context) {
    final larg = MediaQuery.sizeOf(context).width;
    // decodifica já no tamanho da tela: menos memória e menos trabalho da GPU
    final px = (larg * MediaQuery.devicePixelRatioOf(context)).round();
    final estado = c.paginas[k] ?? 'pendente';
    final arquivos = c.arquivosTraduzidos(k);
    final d = c.dims[k];
    if (estado == 'pendente' || arquivos.isEmpty) {
      processador.priorizar(c, k); // está na tela: passa na frente
      final alt = d == null ? larg * 1.4 : larg * d[1] / d[0];
      return SizedBox(
        height: alt,
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 8),
            Text('Página ${int.parse(k)}'),
          ]),
        ),
      );
    }
    final v = c.versao[k] ?? 0;
    processador.marcarVista(c, k);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (estado.startsWith('falha'))
          Container(
            color: context.extras.aviso.withValues(alpha: .15),
            padding: const EdgeInsets.all(8),
            child: Text('Página ${int.parse(k)}: ${rotulos[estado] ?? estado}', style: TextStyle(color: context.extras.aviso)),
          ),
        for (final f in arquivos)
          Image.file(
            f,
            key: ValueKey('${f.path}#$v'),
            width: larg,
            cacheWidth: px,
            fit: BoxFit.fitWidth,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
          ),
      ],
    );
  }
}
