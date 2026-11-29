// Peças falsas para testar a esteira sem celular (sem ML Kit, OpenCV nem GPU).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/servicos/trabalhador.dart';
import 'package:tradutor_manga/servicos/tradutor.dart';

/// PNG mínimo (só assinatura + IHDR): suficiente para ler as dimensões.
Uint8List png(int w, int h) {
  final b = ByteData(33);
  const sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  for (var i = 0; i < 8; i++) {
    b.setUint8(i, sig[i]);
  }
  b.setUint32(8, 13);
  for (var i = 0; i < 4; i++) {
    b.setUint8(12 + i, 'IHDR'.codeUnitAt(i));
  }
  b.setUint32(16, w);
  b.setUint32(20, h);
  return b.buffer.asUint8List();
}

class TrilhaFalsa implements Trilha {
  final ordem = <String>[]; // páginas abertas, na ordem
  final abertas = <int>{};
  int vezesAnalisar = 0;
  Duration atraso;
  TrilhaFalsa([this.atraso = Duration.zero]);

  @override
  Future<Aberta> abrir(int pag, String caminho, bool precisaOcr) async {
    await Future<void>.delayed(atraso);
    if (!File(caminho).existsSync()) throw const FileSystemException('sumiu');
    abertas.add(pag);
    ordem.add(caminho.split('/').last.split('.').first);
    return Aberta(800, 1200, precisaOcr ? [FaixaOcr(0, 1, 1, 1, Uint8List(4))] : []);
  }

  @override
  Future<(List<String>, List<String>, bool)> analisar(int pag, List<Linha> linhas, Config cfg) async {
    vezesAnalisar++;
    final textos = [for (final l in linhas) l.texto];
    return (textos, <String>[], textos.isEmpty);
  }

  @override
  Future<List<Desenho>> finalizar(int pag, Map<String, String> traducoes) async => [];

  @override
  Future<List<String>> compor(int pag, List<Camada> camadas, String pasta, String chave, int qualidade) async {
    abertas.remove(pag);
    File('$pasta/${chave}_0.jpg').writeAsBytesSync([1, 2, 3]);
    return ['${chave}_0.jpg'];
  }

  @override
  Future<void> descartar(int pag) async => abertas.remove(pag);

  final dicionarios = <String>[];
  @override
  Future<void> carregarDicionario(String idioma, Uint8List palavras) async => dicionarios.add(idioma);
}

class OcrFalso implements Ocr {
  int leituras = 0;
  Object? erro;
  List<Linha> linhas = [Linha(10, 10, 200, 40, '안녕하세요')];
  @override
  Future<List<Linha>> ler(Aberta pagina) async {
    leituras++;
    if (erro != null) throw erro!;
    return linhas;
  }

  /// Chamado ao fechar o OCR (fim do capítulo): permite agir nessa janela.
  Future<void> Function()? aoFechar;

  @override
  Future<void> fechar() async => aoFechar?.call();
}

class ModelosFalsos implements GerenciadorModelos {
  final baixados = <String>{'en'};
  bool baixarFunciona = true;
  Object? erro; // lançado por todas as chamadas (ex.: MissingPluginException)
  int downloads = 0;

  @override
  Future<bool> baixado(String c) async {
    if (erro != null) throw erro!;
    return baixados.contains(c);
  }

  @override
  Future<bool> baixar(String c) async {
    if (erro != null) throw erro!;
    downloads++;
    if (baixarFunciona) baixados.add(c);
    return baixarFunciona;
  }

  @override
  Future<bool> apagar(String c) async {
    if (erro != null) throw erro!;
    return baixados.remove(c);
  }
}

class MotorFalso implements MotorTraducao {
  final mapa = <String, String>{'안녕하세요': 'Olá'};
  int chamadas = 0;
  Object? erro;
  @override
  Future<String> traduzir(String texto) async {
    chamadas++;
    if (erro != null) throw erro!;
    return mapa[texto] ?? 'tradução de $texto';
  }

  @override
  Future<void> fechar() async {}
}

class AmbienteFalso implements Ambiente {
  final Directory raiz = Directory.systemTemp.createTempSync('tm_teste_');
  final trilhas = <TrilhaFalsa>[];
  final ocr = OcrFalso();
  final modelos = ModelosFalsos();
  final motor = MotorFalso();
  final int nTrilhas;
  AmbienteFalso({this.nTrilhas = 2});

  @override
  Future<Directory> pastaDados() async => raiz;
  @override
  Future<Directory> pastaTemporaria() async => raiz.createTempSync('tmp');
  @override
  Future<List<Trilha>> criarTrilhas() async {
    trilhas.addAll([for (var i = 0; i < nTrilhas; i++) TrilhaFalsa()]);
    return trilhas;
  }

  @override
  Ocr criarOcr(String idioma) => ocr;
  @override
  Tradutor criarTradutor(String de, String para, cache) =>
      Tradutor(de, para, cache, modelos: modelos, motor: (_, _) => motor);
  @override
  Future<List<Camada>> desenhar(List<Desenho> desenhos) async => [];

  @override
  Future<Uint8List?> dicionario(String idioma) async =>
      idioma == 'en' ? Uint8List.fromList('am\nhello\ni\nwhere'.codeUnits) : null;

  void apagar() => raiz.deleteSync(recursive: true);
}

final pluginAusente = MissingPluginException('No implementation found for method nlp#manageLanguageModelModels');
