// Escolha dos tradutores: quais motores online estão ligados e em que ordem
// (tradutores.json) + modelo/região/servidor de cada um. As CHAVES ficam só no
// cofre do aparelho (Keystore do Android via flutter_secure_storage): nunca
// neste arquivo, no estado do capítulo ou no .cbz.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../servicos/tradutor.dart';

abstract class Cofre {
  Future<String?> ler(String nome);
  Future<void> gravar(String nome, String valor);
  Future<void> apagar(String nome);
}

class CofreSeguro implements Cofre {
  static const _s = FlutterSecureStorage();
  @override
  Future<String?> ler(String nome) => _s.read(key: nome);
  @override
  Future<void> gravar(String nome, String valor) => _s.write(key: nome, value: valor);
  @override
  Future<void> apagar(String nome) => _s.delete(key: nome);
}

class Preferencias {
  final File arquivo;
  final Cofre cofre;
  final http.Client Function() _cliente;

  /// Motores online ligados, na ordem de uso (o ML Kit vem sempre depois).
  final cadeia = <String>[];
  final _extras = <String, String>{};

  Preferencias(this.arquivo, this.cofre, {http.Client Function()? cliente}) : _cliente = cliente ?? http.Client.new {
    try {
      final j = jsonDecode(arquivo.readAsStringSync()) as Map;
      cadeia.addAll([for (final id in (j['cadeia'] as List? ?? const [])) if (motoresOnline.containsKey(id)) '$id']);
      _extras.addAll({for (final e in ((j['extras'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'});
    } catch (_) {}
  }

  void _salvar() {
    arquivo.parent.createSync(recursive: true);
    arquivo.writeAsStringSync(jsonEncode({'cadeia': cadeia, 'extras': _extras}));
  }

  String get padrao => cadeia.isEmpty ? 'mlkit' : cadeia.first;

  String extra(String id) => _extras[id] ?? motoresOnline[id]?.extraPadrao ?? '';
  void mudarExtra(String id, String valor) {
    _extras[id] = valor.trim();
    _salvar();
  }

  Future<String> chave(String id) async => (await cofre.ler('chave_$id')) ?? '';
  Future<void> guardarChave(String id, String valor) =>
      valor.trim().isEmpty ? cofre.apagar('chave_$id') : cofre.gravar('chave_$id', valor.trim());

  void ligar(String id, bool ligado) {
    cadeia.remove(id);
    if (ligado) cadeia.add(id);
    _salvar();
  }

  /// Sobe uma posição na ordem de uso.
  void subir(String id) {
    final i = cadeia.indexOf(id);
    if (i <= 0) return;
    cadeia
      ..removeAt(i)
      ..insert(i - 1, id);
    _salvar();
  }

  /// Ordem dos online para um capítulo: o escolhido primeiro, depois o resto
  /// da cadeia ('' = padrão; 'mlkit' = nenhum online).
  List<String> ordemPara(String escolhido) => switch (escolhido) {
        'mlkit' => const [],
        '' => List.of(cadeia),
        _ => [if (motoresOnline.containsKey(escolhido)) escolhido, ...cadeia.where((x) => x != escolhido)],
      };

  /// [extra] = valor ainda não salvo (botão "Testar" das configurações).
  MotorTraducao criar(String id, String de, String para, String chave, {String? extra}) =>
      criarMotorOnline(id, de, para, chave, extra ?? this.extra(id), cliente: _cliente());

  /// Motores prontos para usar (sem chave obrigatória ficam de fora).
  Future<List<MotorTraducao>> motores(String escolhido, String de, String para) async => [
        for (final id in ordemPara(escolhido))
          if ((await chave(id)) case final k when k.isNotEmpty || !motoresOnline[id]!.chaveObrigatoria)
            criar(id, de, para, k)
      ];
}
