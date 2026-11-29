// Senha do app: só o hash PBKDF2-HMAC-SHA256 (com sal aleatório) fica
// guardado, no cofre do aparelho (Keystore). Esqueceu a senha = só apagando
// os dados do app (avisado ao criar). Erros seguidos impõem espera crescente
// (gravada no cofre: fechar o app não zera).
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'preferencias.dart' show Cofre;

/// PBKDF2-HMAC-SHA256 (RFC 8018).
Uint8List pbkdf2(List<int> senha, List<int> sal, int iteracoes, int tamanho) {
  final hmac = Hmac(sha256, senha);
  final out = BytesBuilder();
  for (var bloco = 1; out.length < tamanho; bloco++) {
    var u = hmac.convert([...sal, bloco >> 24 & 255, bloco >> 16 & 255, bloco >> 8 & 255, bloco & 255]).bytes;
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iteracoes; i++) {
      u = hmac.convert(u).bytes;
      for (var k = 0; k < t.length; k++) {
        t[k] ^= u[k];
      }
    }
    out.add(t);
  }
  return out.toBytes().sublist(0, tamanho);
}

/// Comparação sem atalho (o tempo não revela quantos bytes acertou).
bool iguais(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var d = 0;
  for (var i = 0; i < a.length; i++) {
    d |= a[i] ^ b[i];
  }
  return d == 0;
}

/// Minutos fora do app até pedir a senha de novo (0 = na hora).
const opcoesMinutos = {0: 'Na hora', 1: 'Depois de 1 minuto', 5: 'Depois de 5 minutos', 15: 'Depois de 15 minutos'};

/// Erros seguidos antes de começar a esperar.
const errosLivres = 5;

class Seguranca {
  final Cofre cofre;
  final DateTime Function() agora;

  /// Iterações do PBKDF2: 30 mil ≈ 0,2 s no PC, ~1 s num celular barato
  /// (120 mil levaria ~3 s a cada desbloqueio). O hash fica no Keystore e
  /// erros seguidos impõem espera: força bruta não passa por aqui.
  final int iteracoes;

  String? _hash; // pbkdf2-sha256$iteracoes$sal$hash (base64)
  int minutos = 0;
  bool biometria = false;
  bool ocultar = true; // esconder nos apps recentes
  int _erros = 0;
  DateTime? _esperarAte;

  Seguranca(this.cofre, {DateTime Function()? agora, this.iteracoes = 30000}) : agora = agora ?? DateTime.now;

  bool get ativa => _hash != null;

  Future<void> carregar() async {
    _hash = await cofre.ler('senha_hash');
    final cfg = await cofre.ler('senha_cfg');
    if (cfg != null) {
      try {
        final j = jsonDecode(cfg) as Map;
        minutos = j['min'] as int? ?? 0;
        biometria = j['bio'] == true;
        ocultar = j['ocultar'] != false;
        _erros = j['erros'] as int? ?? 0;
        final ate = j['ate'] as int?;
        _esperarAte = ate == null ? null : DateTime.fromMillisecondsSinceEpoch(ate);
      } catch (_) {}
    }
  }

  Future<void> _gravarCfg() => cofre.gravar(
      'senha_cfg',
      jsonEncode({
        'min': minutos,
        'bio': biometria,
        'ocultar': ocultar,
        'erros': _erros,
        if (_esperarAte != null) 'ate': _esperarAte!.millisecondsSinceEpoch,
      }));

  Future<void> configurar({int? minutos, bool? biometria, bool? ocultar}) {
    if (minutos != null) this.minutos = minutos;
    if (biometria != null) this.biometria = biometria;
    if (ocultar != null) this.ocultar = ocultar;
    return _gravarCfg();
  }

  /// Mínimo de 4 caracteres (PIN de 4 dígitos serve).
  static String? problema(String senha) => senha.length < 4 ? 'use pelo menos 4 caracteres' : null;

  Future<void> definirSenha(String senha) async {
    final p = problema(senha);
    if (p != null) throw ArgumentError(p);
    final r = math.Random.secure();
    final sal = Uint8List.fromList(List.generate(16, (_) => r.nextInt(256)));
    final it = iteracoes;
    final h = await Isolate.run(() => pbkdf2(utf8.encode(senha), sal, it, 32));
    _hash = 'pbkdf2-sha256\$$it\$${base64.encode(sal)}\$${base64.encode(h)}';
    await cofre.gravar('senha_hash', _hash!);
    _erros = 0;
    _esperarAte = null;
    await _gravarCfg();
  }

  Future<void> remover() async {
    _hash = null;
    biometria = false;
    await cofre.apagar('senha_hash');
    await _gravarCfg();
  }

  /// Quanto falta para poder tentar de novo (null = pode agora).
  Duration? get espera {
    final ate = _esperarAte;
    if (ate == null) return null;
    final falta = ate.difference(agora());
    return falta.isNegative ? null : falta;
  }

  /// true = senha certa. Errou [errosLivres] vezes seguidas: espera 30 s,
  /// dobrando a cada erro (até 1 h). Durante a espera, nem confere.
  Future<bool> conferir(String senha) async {
    final h = _hash;
    if (h == null) return true;
    if (espera != null) return false;
    final partes = h.split('\$');
    if (partes.length != 4) return false;
    final it = int.parse(partes[1]);
    final sal = base64.decode(partes[2]), alvo = base64.decode(partes[3]);
    final calc = await Isolate.run(() => pbkdf2(utf8.encode(senha), sal, it, alvo.length));
    if (iguais(calc, alvo)) {
      _erros = 0;
      _esperarAte = null;
      await _gravarCfg();
      return true;
    }
    _erros++;
    if (_erros >= errosLivres) {
      final s = math.min(3600, 30 * (1 << math.min(7, _erros - errosLivres)));
      _esperarAte = agora().add(Duration(seconds: s));
    }
    await _gravarCfg();
    return false;
  }
}
