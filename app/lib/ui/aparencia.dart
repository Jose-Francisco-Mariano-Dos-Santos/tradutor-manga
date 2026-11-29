// Aparência: temas prontos em cima; "Personalizar" (destaque, fundo, cantos,
// texto, grade/lista) abre por baixo. Tudo muda na hora (pré-visualização ao vivo).
import 'package:material_ui/material_ui.dart';

import '../dados/aparencia.dart';
import 'tema.dart';

class TelaAparencia extends StatelessWidget {
  const TelaAparencia({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: aparencia,
      builder: (context, _) {
        final a = aparencia.atual;
        return Scaffold(
          appBar: AppBar(title: const Text('Aparência')),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            const _Previa(),
            const SizedBox(height: 20),
            Text('Temas', style: context.textos.titleMedium),
            const SizedBox(height: 8),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.6,
              children: [for (final p in presets) _CartaoPreset(p, escolhido: a.preset == p.id)],
            ),
            const SizedBox(height: 12),
            Card(
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const ValueKey('personalizar'),
                  initiallyExpanded: a.personalizada,
                  leading: const Icon(Icons.tune),
                  title: const Text('Personalizar'),
                  subtitle: Text(a.personalizada ? 'Por cima do tema "${a.base.nome}"' : 'Cor, fundo, cantos e texto'),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Cor de destaque', style: context.textos.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      _Bolinha(null, escolhida: a.destaque == null, cor: a.base.destaque),
                      for (final c in coresDestaque) _Bolinha(c, escolhida: a.destaque == c, cor: c),
                    ]),
                    const SizedBox(height: 16),
                    Text('Fundo', style: context.textos.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final e in fundos.entries)
                        ChoiceChip(
                          label: Text(e.value),
                          selected: a.fundo == e.key,
                          onSelected: (_) => aparencia.mudar((x) => x.fundo = e.key),
                        ),
                    ]),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Cantos retos'),
                      value: a.cantosRetos,
                      onChanged: (v) => aparencia.mudar((x) => x.cantosRetos = v),
                    ),
                    Text('Tamanho do texto: ${(a.escalaTexto * 100).round()}%', style: context.textos.labelLarge),
                    Slider(
                      value: a.escalaTexto,
                      min: 0.9,
                      max: 1.3,
                      divisions: 4,
                      label: '${(a.escalaTexto * 100).round()}%',
                      onChanged: (v) => aparencia.mudar((x) => x.escalaTexto = v),
                    ),
                    if (a.personalizada)
                      TextButton.icon(
                        onPressed: () => aparencia.mudar((x) {
                          x.destaque = null;
                          x.fundo = 'tema';
                          x.cantosRetos = false;
                          x.escalaTexto = 1.0;
                        }),
                        icon: const Icon(Icons.restart_alt),
                        label: const Text('Voltar ao tema'),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text('Biblioteca', style: context.textos.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, icon: Icon(Icons.grid_view), label: Text('Grade')),
                ButtonSegment(value: false, icon: Icon(Icons.view_agenda_outlined), label: Text('Lista')),
              ],
              selected: {a.grade},
              onSelectionChanged: (v) => aparencia.mudar((x) => x.grade = v.first),
            ),
          ]),
        );
      },
    );
  }
}

class _CartaoPreset extends StatelessWidget {
  final Preset p;
  final bool escolhido;
  const _CartaoPreset(this.p, {required this.escolhido});

  @override
  Widget build(BuildContext context) {
    final texto = Color(p.escuro ? 0xFFEDEDF0 : 0xFF17171C);
    return Material(
      key: ValueKey('preset-${p.id}'),
      color: Color(p.fundo),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: escolhido ? context.cores.primary : context.cores.outlineVariant, width: escolhido ? 2.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => aparencia.mudar((x) {
          x.preset = p.id;
          x.destaque = null;
          x.fundo = 'tema';
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                color: Color(p.superficie),
                shape: BoxShape.circle,
                border: Border.all(color: Color(p.destaque), width: 7),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(p.nome, maxLines: 2, style: TextStyle(color: texto, fontSize: 13, fontWeight: FontWeight.w500)),
            ),
            if (escolhido) Icon(Icons.check_circle, size: 18, color: Color(p.destaque)),
          ]),
        ),
      ),
    );
  }
}

class _Bolinha extends StatelessWidget {
  final int? valor; // null = a do tema
  final bool escolhida;
  final int cor;
  const _Bolinha(this.valor, {required this.escolhida, required this.cor});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: valor == null ? 'A do tema' : 'Cor',
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => aparencia.mudar((x) => x.destaque = valor),
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: Color(cor),
              shape: BoxShape.circle,
              border: Border.all(color: escolhida ? context.cores.onSurface : Colors.transparent, width: 3),
            ),
            child: valor == null
                ? Icon(Icons.auto_awesome, size: 16, color: Color(textoSobre(cor)))
                : (escolhida ? Icon(Icons.check, size: 18, color: Color(textoSobre(cor))) : null),
          ),
        ),
      );
}

/// Miniatura do app com o tema atual: barra, capas e botão.
class _Previa extends StatelessWidget {
  const _Previa();
  @override
  Widget build(BuildContext context) {
    final cs = context.cores;
    Widget capa(double t) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              height: 70,
              decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
              alignment: Alignment.bottomCenter,
              child: t < 1 ? LinearProgressIndicator(value: t, minHeight: 3) : null,
            ),
            const SizedBox(height: 4),
            Container(height: 6, width: 40, color: cs.onSurface.withValues(alpha: .5)),
          ]),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Biblioteca', style: context.textos.titleMedium),
          const Spacer(),
          Icon(Icons.search, size: 18, color: cs.onSurface),
        ]),
        const SizedBox(height: 10),
        Row(children: [capa(1), const SizedBox(width: 8), capa(.6), const SizedBox(width: 8), capa(1)]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: Container(
              height: 34,
              decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: BorderRadius.circular(10)),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                Icon(Icons.auto_stories, size: 18, color: cs.primary),
                Icon(Icons.star_outline, size: 18, color: cs.onSurface),
                Icon(Icons.person_outline, size: 18, color: cs.onSurface),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(onPressed: () {}, icon: const Icon(Icons.add, size: 18), label: const Text('Novo')),
        ]),
      ]),
    );
  }
}
