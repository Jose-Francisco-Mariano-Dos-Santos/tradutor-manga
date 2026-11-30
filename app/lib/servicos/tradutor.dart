// Tradução: cadeia de motores online escolhidos pelo usuário (Groq, DeepL,
// Microsoft, Gemini, LibreTranslate; página inteira por pedido) e o ML Kit
// no aparelho sempre por último. Motor que falhar (sem internet, cota,
// chave) passa as falas para o próximo e deixa um aviso.
//
// ML Kit: o modelo de cada idioma é baixado uma vez (~30 MB) e depois
// funciona sem internet. Fala por fala (juntar com separador embaralha).
// Tudo atrás de interfaces ([MotorTraducao], [GerenciadorModelos]) para os
// testes rodarem sem celular.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';
import 'package:http/http.dart' as http;

import '../nucleo/texto.dart';
import 'traducao/deepl.dart';
import 'traducao/gemini.dart';
import 'traducao/groq.dart';
import 'traducao/libretranslate.dart';
import 'traducao/microsoft.dart';
import 'traducao/motor.dart';

export 'traducao/motor.dart';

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

/// Motor online pelo id (ver [motoresOnline]); [extra] = modelo, região ou servidor.
MotorTraducao criarMotorOnline(String id, String de, String para, String chave, String extra, {http.Client? cliente}) =>
    switch (id) {
      'groq' => MotorGroq(de, para, chave, modelo: extra, cliente: cliente),
      'deepl' => MotorDeepl(de, para, chave, cliente: cliente),
      'microsoft' => MotorMicrosoft(de, para, chave, regiao: extra, cliente: cliente),
      'gemini' => MotorGemini(de, para, chave, modelo: extra, cliente: cliente),
      'libre' => MotorLibre(de, para, chave, servidor: extra, cliente: cliente),
      _ => throw ArgumentError.value(id, 'id', 'tradutor desconhecido'),
    };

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

class MotorMlKit extends MotorTraducao {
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

  /// Motores online na ordem de uso; o ML Kit vem depois deles.
  final List<MotorTraducao> online;
  MotorTraducao? _motor;

  /// Troca de motor na última tradução (ex.: "Groq: sem internet → usando DeepL"); null = tudo normal.
  String? aviso;
  final _desligados = <String>{}; // chave inválida/cota do mês: não tenta de novo neste capítulo
  final _contexto = <Par>[]; // últimas falas traduzidas do capítulo (nomes, tom)

  Tradutor(this.de, this.para, this.cache,
      {GerenciadorModelos? modelos, MotorTraducao Function(String, String)? motor, this.online = const []})
      : modelos = modelos ?? GerenciadorMlKit(),
        _criarMotor = motor ?? MotorMlKit.new;

  /// Sobe quando muda o que vai ao tradutor: traduções antigas do cache
  /// (ex.: "Where am I?.." -> "Onde eu sou?") não voltam depois da correção.
  /// v3: a chave inclui o motor.
  static const versaoCache = 4; // 4: falas cortadas entre páginas vão juntas (fase 9c)
  static const tamanhoContexto = 30;
  String _k(String motor, String t) => 'v$versaoCache|$motor|$de|$para|$t';
  bool get mesmoIdioma => linguaDo(de) == linguaDo(para);

  /// ML Kit é o primeiro (sem motor online): avisar do download do idioma.
  bool get offlinePrimeiro => online.isEmpty;

  /// Garante os dois modelos (origem e destino) no aparelho.
  Future<void> preparar() async {
    for (final c in {de, para}) {
      if (!await modelos.baixado(c) && !await modelos.baixar(c)) {
        throw ErroTraducao('não consegui baixar o idioma "$c" (precisa de internet só na 1ª vez)');
      }
    }
    _motor ??= _criarMotor(de, para);
  }

  /// original -> tradução ("" = não traduziu; a fala fica original), na
  /// ordem de leitura recebida. Lança exceção só se nenhum motor funcionou
  /// (o chamador marca a página como falha).
  Future<Map<String, String>> traduzir(Iterable<String> textos) async {
    final lista = textos.toSet().toList();
    if (mesmoIdioma) return {for (final t in lista) t: t};
    final saida = <String, String>{};
    var faltam = lista;
    final falhas = <String>[];
    Object? ultimoErro;
    String? usado;
    for (final m in [...online.where((m) => !_desligados.contains(m.id)), null]) {
      if (faltam.isEmpty) break;
      final id = m?.id ?? 'mlkit';
      final semCache = <String>[];
      for (final t in faltam) {
        final c = cache.get(_k(id, t));
        if (c != null) {
          saida[t] = c;
        } else {
          semCache.add(t);
        }
      }
      faltam = semCache;
      if (faltam.isEmpty) break;
      try {
        final motor = m ?? await _offline();
        final ctx = _contexto.sublist(math.max(0, _contexto.length - tamanhoContexto));
        final r = await motor.traduzirLote([for (final t in faltam) textoParaTraducao(t)], contexto: ctx);
        final resto = <String>[];
        for (var i = 0; i < faltam.length; i++) {
          final t = faltam[i];
          var x = i < r.length ? restaurarTraducao(t, r[i].trim()) : '';
          if (x.isNotEmpty && traducaoSuspeita(t, x, de)) x = '';
          if (x.isEmpty) {
            resto.add(t);
            continue;
          }
          saida[t] = x;
          cache.put(_k(id, t), x);
          _contexto.add((t, x));
          usado ??= id;
        }
        faltam = resto;
      } catch (e) {
        ultimoErro = e;
        falhas.add(mensagemDeErro(e));
        if (m != null && e is ErroTraducao && const {401, 403, 456}.contains(e.status)) _desligados.add(m.id);
      }
    }
    if (_contexto.length > 2 * tamanhoContexto) _contexto.removeRange(0, _contexto.length - tamanhoContexto);
    if (saida.isEmpty && ultimoErro != null) {
      if (falhas.length == 1) throw ultimoErro; // só o ML Kit: erro original (plugin, download)
      throw ErroTraducao(falhas.join(' · '));
    }
    aviso = falhas.isEmpty ? null : '${falhas.join(' · ')} → usando ${nomeMotor(usado ?? 'mlkit')}';
    return {...saida, for (final t in faltam) t: ''};
  }

  Future<MotorTraducao> _offline() async {
    await preparar();
    return _motor!;
  }

  Future<void> fechar() async {
    await _motor?.fechar();
    for (final m in online) {
      await m.fechar();
    }
  }
}
