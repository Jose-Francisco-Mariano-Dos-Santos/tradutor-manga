// Tela de bloqueio por cima de todas as telas (MaterialApp.builder): o que
// estava aberto continua lá embaixo e volta igual depois da senha.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../servicos/bloqueio.dart';

class Porteiro extends StatelessWidget {
  final Widget child;
  final Bloqueio? b; // injetável nos testes
  const Porteiro({super.key, required this.child, this.b});

  @override
  Widget build(BuildContext context) {
    final bl = b ?? bloqueio;
    return ListenableBuilder(
      listenable: bl,
      builder: (context, _) => Stack(children: [
        // embaixo continua montado (estado preservado), mas sem toque nem leitor de tela
        ExcludeSemantics(excluding: bl.bloqueado, child: AbsorbPointer(absorbing: bl.bloqueado, child: child)),
        // Overlay próprio: aqui (MaterialApp.builder) estamos acima do Navigator,
        // e o campo de senha precisa de um Overlay (seleção/cursor) — sem ele o app fechava
        if (bl.bloqueado)
          Positioned.fill(child: Overlay(initialEntries: [OverlayEntry(builder: (_) => TelaBloqueio(b: bl))])),
      ]),
    );
  }
}

class TelaBloqueio extends StatefulWidget {
  final Bloqueio b;
  const TelaBloqueio({super.key, required this.b});
  @override
  State<TelaBloqueio> createState() => _TelaBloqueioState();
}

class _TelaBloqueioState extends State<TelaBloqueio> {
  final _senha = TextEditingController();
  String? _erro;
  bool _conferindo = false;
  Timer? _relogio;

  @override
  void initState() {
    super.initState();
    // biometria ligada: pede a digital já ao abrir
    if (widget.b.seg.biometria) WidgetsBinding.instance.addPostFrameCallback((_) => widget.b.desbloquearComBiometria());
    _relogio = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.b.seg.espera != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _relogio?.cancel();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (_conferindo || widget.b.seg.espera != null) return;
    setState(() => _conferindo = true);
    final ok = await widget.b.desbloquear(_senha.text);
    if (!mounted) return;
    setState(() {
      _conferindo = false;
      _erro = ok ? null : 'Senha errada.';
      _senha.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final espera = widget.b.seg.espera;
    final tema = Theme.of(context);
    return Material(
      color: tema.scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Icon(Icons.lock_outline, size: 56, color: tema.colorScheme.primary),
                const SizedBox(height: 12),
                Text('Tradutor de Mangá', textAlign: TextAlign.center, style: tema.textTheme.titleLarge),
                const SizedBox(height: 24),
                TextField(
                  key: const ValueKey('senha-bloqueio'),
                  controller: _senha,
                  obscureText: true,
                  autofocus: !widget.b.seg.biometria,
                  enabled: espera == null,
                  keyboardType: TextInputType.visiblePassword,
                  decoration: InputDecoration(labelText: 'Senha', border: const OutlineInputBorder(), errorText: _erro),
                  onSubmitted: (_) => _entrar(),
                ),
                if (espera != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Muitas tentativas. Tente de novo em ${espera.inSeconds + 1} s.',
                        style: TextStyle(color: tema.colorScheme.error)),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: espera == null && !_conferindo ? _entrar : null,
                  child: _conferindo
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Entrar'),
                ),
                if (widget.b.seg.biometria)
                  TextButton.icon(
                    onPressed: widget.b.desbloquearComBiometria,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Usar a digital'),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
