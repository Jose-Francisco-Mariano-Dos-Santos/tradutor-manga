// Itens da biblioteca em grade (capa grande) e em lista (miniatura): a capa é
// o conteúdo; o texto se resume ao nome e a uma linha de estado.
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../dados/aparencia.dart';
import '../../dados/biblioteca.dart';
import '../../dados/indice.dart';
import '../tema.dart';

/// Estado do capítulo numa linha: texto, cor, ícone e progresso (só traduzindo).
({String texto, Color? cor, IconData? icone, double? progresso}) estadoDe(BuildContext context, Capitulo c) {
  final total = c.paginas.length;
  if (c.ativo) {
    return (
      texto: c.status == 'fila' ? 'Na fila · ${c.feitas}/$total' : 'Traduzindo ${c.feitas}/$total',
      cor: context.extras.aviso,
      icone: Icons.translate,
      progresso: total == 0 ? null : c.feitas / total,
    );
  }
  if (c.falhas > 0) {
    return (texto: '${c.falhas} pág. com falha', cor: context.cores.error, icone: Icons.error_outline, progresso: null);
  }
  if (c.alerta.isNotEmpty) return (texto: 'Precisa de atenção', cor: context.extras.aviso, icone: Icons.warning_amber, progresso: null);
  return (
    texto: '$total pág. · ${c.cfg.origem.toUpperCase()} → ${c.cfg.destino.toUpperCase()}',
    cor: null,
    icone: null,
    progresso: null,
  );
}

String resumoPasta(int caps, int subpastas) => [
      '$caps capítulo${caps == 1 ? '' : 's'}',
      if (subpastas > 0) '$subpastas pasta${subpastas == 1 ? '' : 's'}',
    ].join(' · ');

class _Imagem extends StatelessWidget {
  final File? arquivo;
  final Widget vazio;
  const _Imagem(this.arquivo, this.vazio);
  @override
  Widget build(BuildContext context) => arquivo == null
      ? vazio
      : Image.file(arquivo!, cacheWidth: 360, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => vazio);
}

/// Marca de seleção por cima da capa.
class _Selecao extends StatelessWidget {
  final bool selecionado;
  const _Selecao(this.selecionado);
  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          color: selecionado ? context.cores.primary.withValues(alpha: .35) : Colors.black.withValues(alpha: .15),
          alignment: Alignment.topRight,
          padding: const EdgeInsets.all(6),
          child: Icon(selecionado ? Icons.check_circle : Icons.radio_button_unchecked,
              color: selecionado ? context.cores.onPrimary : Colors.white),
        ),
      );
}

class _Selo extends StatelessWidget {
  final IconData icone;
  final Color cor;
  const _Selo(this.icone, this.cor);
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(8)),
        child: Icon(icone, size: 16, color: cor),
      );
}

// ------------------------------------------------------------------ grade

class CapaCapitulo extends StatelessWidget {
  final Capitulo c;
  final File? capa;
  final bool favorito, selecionado, selecionando;
  final VoidCallback aoTocar, aoSegurar;
  const CapaCapitulo(this.c, this.capa,
      {super.key,
      required this.favorito,
      required this.selecionado,
      required this.selecionando,
      required this.aoTocar,
      required this.aoSegurar});

  @override
  Widget build(BuildContext context) {
    final e = estadoDe(context, c);
    final r = BorderRadius.circular(12);
    return InkWell(
      key: ValueKey('cap-${c.nome}'),
      borderRadius: r,
      onTap: aoTocar,
      onLongPress: aoSegurar,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: r,
            child: Stack(fit: StackFit.expand, children: [
              ColoredBox(
                color: context.cores.surfaceContainerHigh,
                child: _Imagem(capa, Icon(Icons.menu_book_outlined, size: 40, color: context.cores.onSurface.withValues(alpha: .4))),
              ),
              if (e.icone != null) Positioned(left: 6, top: 6, child: _Selo(e.icone!, e.cor!)),
              if (favorito && !selecionando)
                const Positioned(right: 6, top: 6, child: _Selo(Icons.star, Color(0xFFFFC107))),
              if (e.progresso != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LinearProgressIndicator(value: e.progresso, minHeight: 4, color: e.cor),
                ),
              if (selecionando) _Selecao(selecionado),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        Text(c.nome, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.textos.bodyMedium?.copyWith(height: 1.2)),
        Text(e.texto,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.textos.bodySmall?.copyWith(color: e.cor ?? context.cores.onSurface.withValues(alpha: .6))),
      ]),
    );
  }
}

class CapaPasta extends StatelessWidget {
  final Pasta x;
  final File? capa;
  final int capitulos, subpastas;
  final bool selecionado, selecionando;
  final VoidCallback aoTocar, aoSegurar;
  const CapaPasta(this.x, this.capa,
      {super.key,
      required this.capitulos,
      required this.subpastas,
      required this.selecionado,
      required this.selecionando,
      required this.aoTocar,
      required this.aoSegurar});

  @override
  Widget build(BuildContext context) {
    final cor = Color(x.cor);
    final r = BorderRadius.circular(12);
    return InkWell(
      key: ValueKey('pasta-${x.id}'),
      borderRadius: r,
      onTap: aoTocar,
      onLongPress: aoSegurar,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: ClipRRect(
            borderRadius: r,
            child: Stack(fit: StackFit.expand, children: [
              ColoredBox(color: cor.withValues(alpha: .25), child: _Imagem(capa, const SizedBox())),
              // "pilha": faixa na cor da pasta em cima e ícone no canto
              Positioned(left: 0, right: 0, top: 0, child: Container(height: 6, color: cor)),
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: cor, borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.folder, size: 14, color: Color(textoSobre(x.cor))),
                    const SizedBox(width: 4),
                    Text('$capitulos', style: TextStyle(fontSize: 12, color: Color(textoSobre(x.cor)))),
                  ]),
                ),
              ),
              if (selecionando) _Selecao(selecionado),
            ]),
          ),
        ),
        const SizedBox(height: 6),
        Text(x.nome, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.textos.bodyMedium?.copyWith(height: 1.2)),
        Text(resumoPasta(capitulos, subpastas),
            maxLines: 1, style: context.textos.bodySmall?.copyWith(color: context.cores.onSurface.withValues(alpha: .6))),
      ]),
    );
  }
}

// ------------------------------------------------------------------ lista

class _Miniatura extends StatelessWidget {
  final File? arquivo;
  final Widget vazio;
  final Color? borda;
  const _Miniatura(this.arquivo, this.vazio, {this.borda});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 48,
          height: 68,
          decoration: BoxDecoration(
              color: context.cores.surfaceContainerHighest,
              border: borda == null ? null : Border(left: BorderSide(color: borda!, width: 4))),
          child: _Imagem(arquivo, vazio),
        ),
      );
}

class LinhaCapitulo extends StatelessWidget {
  final Capitulo c;
  final File? capa;
  final bool favorito, selecionado, selecionando;
  final VoidCallback aoTocar, aoSegurar;
  const LinhaCapitulo(this.c, this.capa,
      {super.key,
      required this.favorito,
      required this.selecionado,
      required this.selecionando,
      required this.aoTocar,
      required this.aoSegurar});

  @override
  Widget build(BuildContext context) {
    final e = estadoDe(context, c);
    return Card(
      key: ValueKey('cap-${c.nome}'),
      color: selecionado ? context.cores.primary.withValues(alpha: .22) : null,
      child: InkWell(
        onTap: aoTocar,
        onLongPress: aoSegurar,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            selecionando
                ? SizedBox(width: 48, child: Icon(selecionado ? Icons.check_circle : Icons.radio_button_unchecked))
                : _Miniatura(capa, Icon(Icons.menu_book_outlined, color: context.cores.onSurface.withValues(alpha: .4))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.nome, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.textos.titleSmall),
                const SizedBox(height: 4),
                Row(children: [
                  if (e.icone != null) ...[Icon(e.icone, size: 14, color: e.cor), const SizedBox(width: 4)],
                  Expanded(
                    child: Text(e.texto,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.textos.bodySmall?.copyWith(color: e.cor ?? context.cores.onSurface.withValues(alpha: .6))),
                  ),
                ]),
                if (e.progresso != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: LinearProgressIndicator(value: e.progresso, color: e.cor, borderRadius: BorderRadius.circular(2)),
                  ),
              ]),
            ),
            if (favorito) const Padding(padding: EdgeInsets.only(left: 8), child: Icon(Icons.star, size: 18, color: Color(0xFFFFC107))),
          ]),
        ),
      ),
    );
  }
}

class LinhaPasta extends StatelessWidget {
  final Pasta x;
  final File? capa;
  final int capitulos, subpastas;
  final bool selecionado, selecionando;
  final VoidCallback aoTocar, aoSegurar;
  const LinhaPasta(this.x, this.capa,
      {super.key,
      required this.capitulos,
      required this.subpastas,
      required this.selecionado,
      required this.selecionando,
      required this.aoTocar,
      required this.aoSegurar});

  @override
  Widget build(BuildContext context) {
    final cor = Color(x.cor);
    return Card(
      key: ValueKey('pasta-${x.id}'),
      color: selecionado ? context.cores.primary.withValues(alpha: .22) : null,
      child: InkWell(
        onTap: aoTocar,
        onLongPress: aoSegurar,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            selecionando
                ? SizedBox(width: 48, child: Icon(selecionado ? Icons.check_circle : Icons.radio_button_unchecked))
                : _Miniatura(capa, Icon(Icons.folder, color: cor, size: 32), borda: cor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.nome, style: context.textos.titleSmall),
                const SizedBox(height: 4),
                Text(resumoPasta(capitulos, subpastas),
                    style: context.textos.bodySmall?.copyWith(color: context.cores.onSurface.withValues(alpha: .6))),
              ]),
            ),
            Icon(Icons.chevron_right, color: cor),
          ]),
        ),
      ),
    );
  }
}
