// Bloqueio do app: pede a senha ao abrir e ao voltar do segundo plano
// depois de N minutos; biometria opcional; com a senha ligada, o conteúdo
// some dos apps recentes (FLAG_SECURE). Seletor de arquivos e compartilhar
// também levam o app para o segundo plano: [semBloquear] não conta essas saídas.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';

import '../dados/preferencias.dart';
import '../dados/seguranca.dart';

abstract class Biometria {
  Future<bool> disponivel();
  Future<bool> autenticar();
}

class BiometriaAparelho implements Biometria {
  final _auth = LocalAuthentication();
  @override
  Future<bool> disponivel() async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> autenticar() async {
    try {
      return await _auth.authenticate(localizedReason: 'Desbloquear o Tradutor de Mangá', biometricOnly: true);
    } catch (_) {
      return false;
    }
  }
}

class Bloqueio extends ChangeNotifier with WidgetsBindingObserver {
  Seguranca? _seg;
  Biometria biometria;
  final MethodChannel? _janela;
  final DateTime Function() agora;
  bool bloqueado = false;
  DateTime? _saiu;
  int _ocupado = 0;

  Bloqueio({Biometria? biometria, MethodChannel? janela, DateTime Function()? agora})
      : biometria = biometria ?? BiometriaAparelho(),
        _janela = janela ?? (Platform.isAndroid ? const MethodChannel('tradutor/janela') : null),
        agora = agora ?? DateTime.now;

  Seguranca get seg => _seg!;
  bool get pronto => _seg != null;

  Future<void> iniciar(Cofre cofre, {int? iteracoes}) async {
    _seg = iteracoes == null ? Seguranca(cofre, agora: agora) : Seguranca(cofre, agora: agora, iteracoes: iteracoes);
    await seg.carregar();
    bloqueado = seg.ativa;
    await aplicarJanela();
    WidgetsBinding.instance.addObserver(this);
    notifyListeners();
  }

  /// FLAG_SECURE só com a senha ligada (sem senha, capturas de tela funcionam).
  Future<void> aplicarJanela() async {
    try {
      await _janela?.invokeMethod('seguro', seg.ativa && seg.ocultar);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!pronto || !seg.ativa) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_ocupado == 0) _saiu ??= agora();
    } else if (state == AppLifecycleState.resumed) {
      final saiu = _saiu;
      _saiu = null;
      if (saiu != null && !bloqueado && agora().difference(saiu).inSeconds >= seg.minutos * 60) {
        bloqueado = true;
        notifyListeners();
      }
    }
  }

  /// Roda [acao] (seletor de arquivos, compartilhar) sem bloquear na volta.
  Future<T> semBloquear<T>(Future<T> Function() acao) async {
    _ocupado++;
    try {
      return await acao();
    } finally {
      _ocupado--;
    }
  }

  Future<bool> desbloquear(String senha) async {
    final ok = await seg.conferir(senha);
    if (ok) {
      bloqueado = false;
      notifyListeners();
    }
    return ok;
  }

  Future<bool> desbloquearComBiometria() async {
    if (!seg.biometria) return false;
    final ok = await semBloquear(biometria.autenticar);
    if (ok) {
      bloqueado = false;
      notifyListeners();
    }
    return ok;
  }

  Future<void> ligar(String senha) async {
    await seg.definirSenha(senha);
    await aplicarJanela();
    notifyListeners();
  }

  /// Tira a senha (pede a atual).
  Future<bool> desligar(String atual) async {
    if (!await seg.conferir(atual)) return false;
    await seg.remover();
    await aplicarJanela();
    notifyListeners();
    return true;
  }

  Future<bool> trocar(String atual, String nova) async {
    if (!await seg.conferir(atual)) return false;
    await seg.definirSenha(nova);
    notifyListeners();
    return true;
  }

  Future<void> configurar({int? minutos, bool? biometria, bool? ocultar}) async {
    await seg.configurar(minutos: minutos, biometria: biometria, ocultar: ocultar);
    await aplicarJanela();
    notifyListeners();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

final bloqueio = Bloqueio();
