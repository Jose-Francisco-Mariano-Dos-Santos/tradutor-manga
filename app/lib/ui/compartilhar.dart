// Compartilhar por link na mesma Wi-Fi (TelaLink: QR + link enquanto a tela
// estiver aberta) e receber (TelaReceber: colar ou ler o QR, ver o que muda,
// baixar só o novo).
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../dados/pacote.dart';
import '../servicos/bloqueio.dart';
import '../servicos/compartilhar/cliente.dart';
import '../servicos/compartilhar/servidor.dart';
import '../servicos/processador.dart';
import 'tema.dart';

class TelaLink extends StatefulWidget {
  final Escopo escopo;
  final String titulo;
  final Processador? proc;
  const TelaLink({super.key, required this.escopo, required this.titulo, this.proc});
  @override
  State<TelaLink> createState() => _TelaLinkState();
}

class _TelaLinkState extends State<TelaLink> {
  Processador get p => widget.proc ?? processador;
  ServidorCompartilhar? _srv;
  List<String> _ips = const [];
  String? _ip, _erro;

  @override
  void initState() {
    super.initState();
    _iniciar();
  }

  Future<void> _iniciar() async {
    try {
      final s = await p.servidor(widget.escopo, widget.titulo);
      await s.iniciar();
      s.aoMudar = () {
        if (mounted) setState(() {});
      };
      final ips = await enderecosLocais();
      if (!mounted) return await s.parar();
      setState(() {
        _srv = s;
        _ips = ips;
        _ip = ips.firstOrNull;
        _erro = null;
      });
    } catch (e) {
      if (mounted) setState(() => _erro = 'Não consegui abrir o link: $e');
    }
  }

  @override
  void dispose() {
    _srv?.parar('tela fechada');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = _srv;
    final link = s != null && s.ativo && _ip != null ? s.link(_ip!) : null;
    final n = s?.capitulos().length ?? 0;
    final estilo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Link na Wi-Fi')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(widget.titulo, style: estilo.titleLarge),
        Text('$n capítulo${n == 1 ? '' : 's'}', style: estilo.bodySmall),
        const SizedBox(height: 16),
        if (_erro != null)
          Text(_erro!, style: TextStyle(color: context.cores.error))
        else if (s == null)
          const Center(child: CircularProgressIndicator())
        else if (!s.ativo) ...[
          Text('O link parou: ${s.motivoParada ?? 'parado'}.'),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () {
              setState(() => _srv = null);
              _iniciar();
            },
            icon: const Icon(Icons.refresh),
            label: const Text('Gerar outro link'),
          ),
        ] else if (_ips.isEmpty)
          const Text('Sem Wi-Fi. Conecte os dois aparelhos na mesma rede (ou ligue o roteador do celular e '
              'conecte o outro nele) e abra esta tela de novo.')
        else ...[
          Center(
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              child: QrImageView(data: link!, size: 220, backgroundColor: Colors.white),
            ),
          ),
          const SizedBox(height: 12),
          SelectableText(link, key: const ValueKey('link'), textAlign: TextAlign.center, style: estilo.titleSmall),
          if (_ips.length > 1)
            Center(
              child: DropdownButton<String>(
                value: _ip,
                items: [for (final ip in _ips) DropdownMenuItem(value: ip, child: Text(ip))],
                onChanged: (v) => setState(() => _ip = v),
              ),
            ),
          Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            TextButton.icon(
              icon: const Icon(Icons.copy),
              label: const Text('Copiar'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: link));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Link copiado.')));
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.share_outlined),
              label: const Text('Enviar'),
              onPressed: () => bloqueio.semBloquear(() => SharePlus.instance.share(ShareParams(text: link))),
            ),
          ]),
          const SizedBox(height: 8),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text('• Outro celular com o app: ⋮ › Receber por link e leia o QR. Baixa só o que é novo '
                  'ou mudou, com pastas e favoritos.\n'
                  '• Navegador (celular ou PC): abra o link e baixe os .cbz.\n'
                  '• Terminal: curl -OJ <link>\n\n'
                  'Funciona só na mesma rede e enquanto esta tela estiver aberta (para sozinho depois de '
                  '30 min sem uso). Quem tiver o link baixa o que está aqui: não poste em público.'),
            ),
          ),
          if (s.registro.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Baixados', style: estilo.titleSmall),
            for (final r in s.registro.reversed) Text(r, style: estilo.bodySmall),
          ],
        ],
      ]),
    );
  }
}

class TelaReceber extends StatefulWidget {
  final Processador? proc;
  final String? linkInicial;
  const TelaReceber({super.key, this.proc, this.linkInicial});
  @override
  State<TelaReceber> createState() => _TelaReceberState();
}

class _TelaReceberState extends State<TelaReceber> {
  Processador get p => widget.proc ?? processador;
  late final _campo = TextEditingController(text: widget.linkInicial ?? '');
  final _cli = ClienteCompartilhar();
  Uri? _link;
  ListaRemota? _lista;
  PlanoSincronia? _plano;
  ResultadoImportacao? _resultado;
  String? _erro, _etapa;
  double? _fracao;
  bool _ocupado = false, _cancelar = false;

  @override
  void dispose() {
    _cancelar = true;
    _cli.fechar();
    _campo.dispose();
    super.dispose();
  }

  Future<void> _buscar() async {
    final u = normalizarLink(_campo.text);
    if (u == null) {
      setState(() => _erro = 'Cole o link mostrado no outro aparelho (http://…/c/…).');
      return;
    }
    setState(() {
      _ocupado = true;
      _erro = null;
      _plano = null;
      _resultado = null;
    });
    try {
      final l = await _cli.lista(u);
      if (!mounted) return;
      setState(() {
        _link = u;
        _lista = l;
        _plano = planejar(p.bib, l);
      });
    } on ErroCompartilhar catch (e) {
      if (mounted) setState(() => _erro = e.mensagem);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _receber() async {
    setState(() {
      _ocupado = true;
      _cancelar = false;
    });
    try {
      final r = await p.sincronizar(_link!, _plano!, cliente: _cli, cancelado: () => _cancelar,
          progresso: (nome, i, total, f) {
        if (mounted) {
          setState(() {
            _etapa = 'Baixando ${i + 1} de $total: $nome';
            _fracao = f == null ? null : (i + f) / total;
          });
        }
      });
      if (mounted) setState(() => _resultado = r);
    } finally {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _etapa = null;
          _plano = null;
        });
      }
    }
  }

  Future<void> _lerQr() async {
    final lido = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const _LeitorQr()));
    if (lido == null || !mounted) return;
    _campo.text = lido;
    _buscar();
  }

  @override
  Widget build(BuildContext context) {
    final pl = _plano;
    final estilo = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Receber por link')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('No outro aparelho: segure o dedo nos capítulos ou pastas › compartilhar › Link na Wi-Fi. '
            'Os dois precisam estar na mesma rede.'),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('campo-link'),
          controller: _campo,
          enabled: !_ocupado,
          decoration: const InputDecoration(labelText: 'Link', hintText: 'http://192.168.…/c/…'),
          keyboardType: TextInputType.url,
          onSubmitted: (_) => _buscar(),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
              onPressed: _ocupado ? null : _lerQr, icon: const Icon(Icons.qr_code_scanner), label: const Text('Ler QR')),
          FilledButton(onPressed: _ocupado ? null : _buscar, child: const Text('Buscar')),
        ]),
        if (_erro != null) ...[
          const SizedBox(height: 12),
          Text(_erro!, style: TextStyle(color: context.cores.error)),
        ],
        if (_etapa != null) ...[
          const SizedBox(height: 16),
          Text(_etapa!),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: _fracao),
          TextButton(onPressed: () => setState(() => _cancelar = true), child: const Text('Cancelar')),
        ] else if (_ocupado)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        if (pl != null && !_ocupado) ...[
          const SizedBox(height: 16),
          Text(_lista!.titulo, style: estilo.titleMedium),
          if (pl.vazio) const Text('Tudo em dia: nada para receber.'),
          for (final c in pl.novos) ListTile(dense: true, leading: const Icon(Icons.add), title: Text(c.nome),
              subtitle: Text(['${c.paginas} páginas', if (c.pasta.isNotEmpty) c.pasta.join(' › ')].join(' · '))),
          for (final c in pl.atualizar)
            ListTile(dense: true, leading: const Icon(Icons.sync), title: Text(c.nome), subtitle: const Text('mais novo lá')),
          for (final n in pl.paraLixeira)
            ListTile(dense: true, leading: const Icon(Icons.delete_outline), title: Text(n),
                subtitle: const Text('apagado lá: vai para a lixeira daqui')),
          if (pl.iguais.isNotEmpty) Text('${pl.iguais.length} já em dia.', style: estilo.bodySmall),
          if (!pl.vazio)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.icon(
                key: const ValueKey('receber'),
                onPressed: _receber,
                icon: const Icon(Icons.download),
                label: Text('Receber (${pl.baixar.length} capítulo${pl.baixar.length == 1 ? '' : 's'})'),
              ),
            ),
        ],
        if (_resultado != null) ...[
          const SizedBox(height: 16),
          Text(_resultado!.resumo().isEmpty ? 'Pronto.' : _resultado!.resumo()),
        ],
      ]),
    );
  }
}

class _LeitorQr extends StatefulWidget {
  const _LeitorQr();
  @override
  State<_LeitorQr> createState() => _LeitorQrState();
}

class _LeitorQrState extends State<_LeitorQr> {
  var _lido = false;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Aponte para o QR do outro aparelho')),
        body: MobileScanner(
          onDetect: (captura) {
            if (_lido) return;
            for (final b in captura.barcodes) {
              final v = b.rawValue;
              if (v != null && normalizarLink(v) != null) {
                _lido = true;
                Navigator.pop(context, v);
                return;
              }
            }
          },
          errorBuilder: (context, erro) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(erro.errorCode == MobileScannerErrorCode.permissionDenied
                  ? 'Sem permissão para a câmera. Libere nas configurações do Android ou cole o link.'
                  : 'Câmera indisponível (${erro.errorCode.name}). Cole o link.'),
            ),
          ),
        ),
      );
}
