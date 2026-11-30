// Peças falsas para testar a esteira sem celular (sem ML Kit, OpenCV nem GPU).
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tradutor_manga/dados/preferencias.dart';
import 'package:tradutor_manga/nucleo/emenda.dart';
import 'package:tradutor_manga/nucleo/letra.dart';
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
  int maxAbertas = 0; // páginas abertas ao mesmo tempo (memória)
  int vezesAnalisar = 0;
  int largura = 800; // da página aberta
  Duration atraso;
  TrilhaFalsa([this.atraso = Duration.zero]);

  /// Letra informada em cada abertura (dica do capítulo) e pedidos de faixas novas.
  final letras = <double?>[];
  final refaixas = <double>[];

  @override
  Future<Aberta> abrir(int pag, String caminho, bool precisaOcr, {double? letra, double alvo = 24}) async {
    await Future<void>.delayed(atraso);
    if (!File(caminho).existsSync()) throw const FileSystemException('sumiu');
    abertas.add(pag);
    if (abertas.length > maxAbertas) maxAbertas = abertas.length;
    ordem.add(caminho.split('/').last.split('.').first);
    _nomes[pag] = ordem.last;
    letras.add(letra);
    return Aberta(largura, 1200, precisaOcr ? _faixa(letra, alvo) : []);
  }

  List<FaixaOcr> _faixa(double? letra, double alvo) =>
      [FaixaOcr(0, escalaOcr(largura, letra, alvo, larguraMax: larguraOcr), 1, 1, Uint8List(4))];

  /// Resposta da repescagem (padrão: nada a reler) e quantas vezes foi pedida.
  Repescagem Function(List<Linha> boas, List<Linha> ruins)? aoRepescar;
  int repescagens = 0;
  @override
  Future<Repescagem> repescar(int pag, List<Linha> boas, List<Linha> ruins) async {
    repescagens++;
    return aoRepescar?.call(boas, ruins) ?? Repescagem(const [], const []);
  }

  @override
  Future<List<FaixaOcr>> faixas(int pag, double? letra, double alvo) async {
    final f = _faixa(letra, alvo);
    refaixas.add(f.first.escala);
    return f;
  }

  /// Falas cortadas pela borda, por página (nome do arquivo sem extensão).
  final bordas = <String, List<Borda>>{};
  final _nomes = <int, String>{};

  @override
  Future<(List<String>, List<String>, bool, List<Borda>)> analisar(int pag, List<Linha> linhas, Config cfg) async {
    vezesAnalisar++;
    final bs = bordas[_nomes[pag]] ?? const <Borda>[];
    final textos = [for (final l in linhas) l.texto, for (final b in bs) b.texto];
    return (textos, <String>[], textos.isEmpty, bs);
  }

  /// Traduções recebidas no finalizar, por página.
  final finalizadas = <String, Map<String, String>>{};

  @override
  Future<List<Desenho>> finalizar(int pag, Map<String, String> traducoes) async {
    finalizadas[_nomes[pag]!] = traducoes;
    return [];
  }

  /// Chamado ao gravar cada página (ex.: refazer no meio da rodada).
  void Function(String chave)? aoCompor;

  @override
  Future<List<String>> compor(int pag, List<Camada> camadas, String pasta, String chave, int qualidade) async {
    aoCompor?.call(chave);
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

  /// Se definido, a leitura depende da escala da faixa (letra pequena/ampliada).
  List<Linha> Function(double escala)? porEscala;

  /// Resposta por faixa (ex.: o mosaico da repescagem); null = segue o padrão.
  List<Linha>? Function(FaixaOcr faixa)? porFaixa;
  @override
  Future<List<Linha>> ler(Aberta pagina) async {
    leituras++;
    if (erro != null) throw erro!;
    if (porFaixa != null && pagina.faixas.isNotEmpty) {
      final r = porFaixa!(pagina.faixas.first);
      if (r != null) return r;
    }
    final f = porEscala;
    return f != null && pagina.faixas.isNotEmpty ? f(pagina.faixas.first.escala) : linhas;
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

class MotorFalso extends MotorTraducao {
  final mapa = <String, String>{'안녕하세요': 'Olá'};
  int chamadas = 0;
  Object? erro;

  /// Segura a tradução até completar (simula a espera da rede).
  Completer<void>? trava;
  final textos = <String>[]; // o que chegou ao tradutor
  @override
  Future<String> traduzir(String texto) async {
    chamadas++;
    textos.add(texto);
    if (trava != null) await trava!.future;
    if (erro != null) throw erro!;
    return mapa[texto] ?? 'tradução de $texto';
  }
}

/// Motor "online" falso: traduz o lote inteiro de uma vez ou lança [erro].
class OnlineFalso extends MotorTraducao {
  @override
  final String id;
  final String prefixo;
  Object? erro;
  final lotes = <List<String>>[];
  final contextos = <List<Par>>[];
  bool fechado = false;
  OnlineFalso(this.id, [String? prefixo]) : prefixo = prefixo ?? '$id:';

  @override
  bool get precisaInternet => true;
  @override
  Future<String> traduzir(String texto) async => (await traduzirLote([texto])).first;
  @override
  Future<List<String>> traduzirLote(List<String> textos, {List<Par> contexto = const []}) async {
    lotes.add(textos);
    contextos.add(contexto);
    if (erro != null) throw erro!;
    return [for (final t in textos) '$prefixo $t'];
  }

  @override
  Future<void> fechar() async => fechado = true;
}

/// Cofre em memória (o real é o Keystore do Android).
class CofreMemoria implements Cofre {
  final m = <String, String>{};
  @override
  Future<String?> ler(String nome) async => m[nome];
  @override
  Future<void> gravar(String nome, String valor) async => m[nome] = valor;
  @override
  Future<void> apagar(String nome) async => m.remove(nome);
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
  final cofre = CofreMemoria();

  /// Respostas HTTP dos tradutores online (nenhum teste usa a internet).
  http.Client cliente = MockClient((_) async => http.Response('{}', 500));

  /// Motores online passados para o último tradutor criado.
  List<MotorTraducao> ultimosOnline = const [];

  @override
  Tradutor criarTradutor(String de, String para, cache, List<MotorTraducao> online) {
    ultimosOnline = online;
    return Tradutor(de, para, cache, modelos: modelos, motor: (_, _) => motor, online: online);
  }

  /// Relógio dos testes de estatística.
  DateTime relogio = DateTime(2026, 11, 29, 12);
  @override
  DateTime agora() => relogio;

  @override
  Preferencias criarPreferencias(Directory dados) =>
      Preferencias(File('${dados.path}/tradutores.json'), cofre, cliente: () => cliente);
  @override
  Future<List<Camada>> desenhar(List<Desenho> desenhos) async => [];

  @override
  Future<Uint8List?> dicionario(String idioma) async =>
      idioma == 'en' ? Uint8List.fromList('am\nhello\ni\nwhere'.codeUnits) : null;

  void apagar() => raiz.deleteSync(recursive: true);
}

final pluginAusente = MissingPluginException('No implementation found for method nlp#manageLanguageModelModels');
