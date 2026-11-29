// Tradução no aparelho (ML Kit): o modelo de cada idioma é baixado uma vez
// (~30 MB) e depois funciona sem internet. Fala por fala (o ML Kit traduz
// uma string por chamada; juntar com separador embaralha), em paralelo, com cache.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../nucleo/texto.dart';

TranslateLanguage linguaDo(String codigo) => switch (codigo) {
      'ko' => TranslateLanguage.korean,
      'ja' => TranslateLanguage.japanese,
      'zh' || 'zh-tw' => TranslateLanguage.chinese,
      'pt' => TranslateLanguage.portuguese,
      'es' => TranslateLanguage.spanish,
      _ => TranslateLanguage.english,
    };

/// Cache de traduções em disco (gravado no máximo a cada 30 s e no fim do capítulo).
class CacheTraducao {
  final File arquivo;
  Map<String, String> _m = {};
  var _sujo = false;
  DateTime _gravado = DateTime.fromMillisecondsSinceEpoch(0);
  static const limite = 60000;

  CacheTraducao(this.arquivo) {
    try {
      _m = (jsonDecode(arquivo.readAsStringSync()) as Map).cast<String, String>();
    } catch (_) {}
  }

  String? get(String k) => _m[k];
  void put(String k, String v) {
    _m.remove(k);
    _m[k] = v; // reinsere no fim: os mais usados ficam
    _sujo = true;
    if (DateTime.now().difference(_gravado).inSeconds >= 30) gravar();
  }

  void gravar() {
    if (!_sujo) return;
    _sujo = false;
    _gravado = DateTime.now();
    if (_m.length > limite) {
      _m = Map.fromEntries(_m.entries.skip(_m.length - limite));
    }
    final tmp = File('${arquivo.path}.tmp');
    tmp.writeAsStringSync(jsonEncode(_m), flush: true);
    tmp.renameSync(arquivo.path);
  }

  void limpar() {
    _m = {};
    _sujo = true;
    gravar();
  }
}

class Tradutor {
  final String de, para;
  final CacheTraducao cache;
  OnDeviceTranslator? _t;
  Tradutor(this.de, this.para, this.cache);

  String _k(String t) => '$de|$para|$t';

  static final _modelos = OnDeviceTranslatorModelManager();

  static Future<bool> modeloBaixado(String codigo) => _modelos.isModelDownloaded(linguaDo(codigo).bcpCode);
  static Future<bool> baixarModelo(String codigo) =>
      _modelos.downloadModel(linguaDo(codigo).bcpCode, isWifiRequired: false);
  static Future<bool> apagarModelo(String codigo) => _modelos.deleteModel(linguaDo(codigo).bcpCode);

  /// Garante os dois modelos (origem e destino) no aparelho.
  Future<void> preparar() async {
    for (final c in {de, para}) {
      if (!await modeloBaixado(c) && !await baixarModelo(c)) {
        throw StateError('não consegui baixar o idioma "$c" (precisa de internet só nesta 1ª vez)');
      }
    }
    _t ??= OnDeviceTranslator(sourceLanguage: linguaDo(de), targetLanguage: linguaDo(para));
  }

  /// original -> tradução ("" = não traduziu; a fala fica original).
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
    if (linguaDo(de) == linguaDo(para)) {
      for (final t in faltam) {
        saida[t] = t;
      }
      return saida;
    }
    await preparar();
    await Future.wait(faltam.map((t) async {
      try {
        var r = (await _t!.translateText(t)).trim();
        if (traducaoSuspeita(t, r, de)) r = '';
        saida[t] = r;
        if (r.isNotEmpty) cache.put(_k(t), r);
      } catch (_) {
        saida[t] = '';
      }
    }));
    return saida;
  }

  Future<void> fechar() async => _t?.close();
}
