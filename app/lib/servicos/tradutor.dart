// Tradução no aparelho (ML Kit): o modelo de cada idioma é baixado uma vez
// (~30 MB) e depois funciona sem internet. Fala por fala (o ML Kit traduz
// uma string por chamada; juntar com separador embaralha), em paralelo, com cache.
//
// O ML Kit fica atrás de interfaces ([MotorTraducao], [GerenciadorModelos])
// para os testes automatizados rodarem sem celular.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../nucleo/texto.dart';

/// Idioma do app -> idioma do ML Kit. Todo idioma de origem e de destino do
/// app precisa estar aqui (testado em test/servicos_test.dart).
TranslateLanguage linguaDo(String codigo) => switch (codigo) {
      'ko' => TranslateLanguage.korean,
      'ja' => TranslateLanguage.japanese,
      'zh' || 'zh-tw' => TranslateLanguage.chinese,
      'pt' => TranslateLanguage.portuguese,
      'es' => TranslateLanguage.spanish,
      'en' => TranslateLanguage.english,
      _ => throw ArgumentError.value(codigo, 'codigo', 'idioma sem modelo de tradução'),
    };

/// O inglês vem embutido no ML Kit: não precisa (nem dá para) baixar/remover.
bool modeloEmbutido(String codigo) => linguaDo(codigo) == TranslateLanguage.english;

/// Mensagem que dá para mostrar ao usuário (sem pilha de chamadas).
String mensagemDeErro(Object e) {
  if (e is MissingPluginException) {
    return 'o tradutor do aparelho não carregou neste aplicativo (reinstale a versão mais nova)';
  }
  if (e is PlatformException) {
    final m = '${e.message ?? ''} ${e.details ?? ''}'.toLowerCase();
    if (m.contains('network') || m.contains('internet') || m.contains('connect') || m.contains('download')) {
      return 'sem internet para baixar o idioma (só é preciso na 1ª vez)';
    }
    return e.message ?? e.code;
  }
  if (e is ErroTraducao) return e.mensagem;
  return e.toString();
}

class ErroTraducao implements Exception {
  final String mensagem;
  const ErroTraducao(this.mensagem);
  @override
  String toString() => mensagem;
}

abstract class MotorTraducao {
  Future<String> traduzir(String texto);
  Future<void> fechar();
}

abstract class GerenciadorModelos {
  Future<bool> baixado(String codigo);
  Future<bool> baixar(String codigo);
  Future<bool> apagar(String codigo);
}

class GerenciadorMlKit implements GerenciadorModelos {
  final _m = OnDeviceTranslatorModelManager();
  @override
  Future<bool> baixado(String c) async => modeloEmbutido(c) || await _m.isModelDownloaded(linguaDo(c).bcpCode);
  @override
  Future<bool> baixar(String c) async =>
      modeloEmbutido(c) || await _m.downloadModel(linguaDo(c).bcpCode, isWifiRequired: false);
  @override
  Future<bool> apagar(String c) async => !modeloEmbutido(c) && await _m.deleteModel(linguaDo(c).bcpCode);
}

class MotorMlKit implements MotorTraducao {
  final OnDeviceTranslator _t;
  MotorMlKit(String de, String para)
      : _t = OnDeviceTranslator(sourceLanguage: linguaDo(de), targetLanguage: linguaDo(para));
  @override
  Future<String> traduzir(String texto) => _t.translateText(texto);
  @override
  Future<void> fechar() => _t.close();
}

/// Cache de traduções em disco, em linhas JSON só de acréscimo: gravar custa
/// só as frases novas (nada de reescrever milhares de linhas na thread da
/// interface). Compactado ao abrir quando passa do limite.
class CacheTraducao {
  final File arquivo;
  final int limite;
  final _m = <String, String>{};
  final _novas = <String>[];
  DateTime _gravado = DateTime.fromMillisecondsSinceEpoch(0);

  CacheTraducao(this.arquivo, {this.limite = 60000}) {
    var linhas = 0;
    try {
      for (final l in const LineSplitter().convert(arquivo.readAsStringSync())) {
        linhas++;
        try {
          final par = jsonDecode(l) as List;
          _m.remove(par[0]);
          _m[par[0] as String] = par[1] as String;
        } catch (_) {
          // linha corrompida (app fechado no meio da gravação): ignora
        }
      }
    } catch (_) {}
    if (_m.length > limite || linhas > 1.5 * limite) _compactar();
  }

  int get tamanho => _m.length;
  String? get(String k) => _m[k];

  void put(String k, String v) {
    _m.remove(k);
    _m[k] = v; // reinsere no fim: as mais recentes ficam na compactação
    _novas.add(jsonEncode([k, v]));
    if (DateTime.now().difference(_gravado).inSeconds >= 30) gravar();
  }

  void gravar() {
    _gravado = DateTime.now();
    if (_novas.isEmpty) return;
    arquivo.parent.createSync(recursive: true);
    arquivo.writeAsStringSync('${_novas.join('\n')}\n', mode: FileMode.append, flush: true);
    _novas.clear();
  }

  void _compactar() {
    while (_m.length > limite) {
      _m.remove(_m.keys.first);
    }
    final tmp = File('${arquivo.path}.tmp');
    tmp.writeAsStringSync(_m.entries.map((e) => '${jsonEncode([e.key, e.value])}\n').join(), flush: true);
    tmp.renameSync(arquivo.path);
    _novas.clear();
  }

  void limpar() {
    _m.clear();
    _novas.clear();
    if (arquivo.existsSync()) arquivo.deleteSync();
  }
}

class Tradutor {
  final String de, para;
  final CacheTraducao cache;
  final GerenciadorModelos modelos;
  final MotorTraducao Function(String de, String para) _criarMotor;
  MotorTraducao? _motor;

  Tradutor(this.de, this.para, this.cache, {GerenciadorModelos? modelos, MotorTraducao Function(String, String)? motor})
      : modelos = modelos ?? GerenciadorMlKit(),
        _criarMotor = motor ?? MotorMlKit.new;

  /// Sobe quando muda o que vai ao tradutor: traduções antigas do cache
  /// (ex.: "Where am I?.." -> "Onde eu sou?") não voltam depois da correção.
  static const versaoCache = 2;
  String _k(String t) => 'v$versaoCache|$de|$para|$t';
  bool get mesmoIdioma => linguaDo(de) == linguaDo(para);

  /// Garante os dois modelos (origem e destino) no aparelho.
  Future<void> preparar() async {
    for (final c in {de, para}) {
      if (!await modelos.baixado(c) && !await modelos.baixar(c)) {
        throw ErroTraducao('não consegui baixar o idioma "$c" (precisa de internet só na 1ª vez)');
      }
    }
    _motor ??= _criarMotor(de, para);
  }

  /// original -> tradução ("" = não traduziu; a fala fica original).
  /// Lança [ErroTraducao]/exceção da plataforma se o tradutor não puder
  /// funcionar (o chamador marca a página como falha).
  Future<Map<String, String>> traduzir(Iterable<String> textos) async {
    final saida = <String, String>{};
    final faltam = <String>{};
    for (final t in textos) {
      final c = cache.get(_k(t));
      if (c != null) {
        saida[t] = c;
      } else {
        faltam.add(t);
      }
    }
    if (faltam.isEmpty) return saida;
    if (mesmoIdioma) return {...saida, for (final t in faltam) t: t};
    await preparar();
    await Future.wait(faltam.map((t) async {
      try {
        var r = restaurarTraducao(t, (await _motor!.traduzir(textoParaTraducao(t))).trim());
        if (traducaoSuspeita(t, r, de)) r = '';
        saida[t] = r;
        if (r.isNotEmpty) cache.put(_k(t), r);
      } catch (_) {
        saida[t] = ''; // uma fala ruim não derruba as outras
      }
    }));
    return saida;
  }

  Future<void> fechar() async => _motor?.fechar();
}
