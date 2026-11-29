// Esteira de processamento: N isolates de trabalho em paralelo; cada página
// passa por abrir (isolate) -> OCR (ML Kit, nativo) -> analisar (isolate) ->
// traduzir (ML Kit, nativo) -> encaixar (isolate) -> texto (GPU) -> gravar
// (isolate). Enquanto uma página espera o OCR, outra está sendo processada.
// Páginas na tela passam na frente.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../dados/biblioteca.dart';
import 'ocr.dart';
import 'render.dart';
import 'trabalhador.dart';
import 'tradutor.dart';

class Processador extends ChangeNotifier {
  late final Biblioteca bib;
  late final CacheTraducao cacheTrad;
  final _trabalhadores = <Trabalhador>[];
  final _fila = <Capitulo>[];
  Capitulo? atual;
  String? aviso; // ex.: baixando o idioma
  final _prioridade = <String, String>{}; // capítulo -> página na tela
  final _emAndamento = <String>{};
  final _cancelados = <String>{};
  var _seqPag = 0;
  var _rodando = false;
  final tempos = <int>[]; // ms por página (para mostrar a velocidade)

  /// Quantos isolates: 1 por ~3 núcleos, entre 1 e 3 (memória de celular barato).
  static int get paralelo => math.max(1, math.min(3, Platform.numberOfProcessors ~/ 3));

  Future<void> iniciar() async {
    final docs = await getApplicationDocumentsDirectory();
    bib = Biblioteca(Directory('${docs.path}/biblioteca'));
    cacheTrad = CacheTraducao(File('${docs.path}/cache_traducao.json'));
    final ttf = (await rootBundle.load('assets/fontes/ComicNeue-Bold.ttf')).buffer.asUint8List();
    for (var i = 0; i < paralelo; i++) {
      _trabalhadores.add(await Trabalhador.iniciar(Uint8List.fromList(ttf)));
    }
    // capítulos interrompidos (app fechado no meio) continuam sozinhos
    for (final c in bib.capitulos().reversed) {
      if (c.ativo) enfileirar(c);
    }
  }

  void enfileirar(Capitulo c) {
    _cancelados.remove(c.nome);
    if (_fila.any((x) => x.nome == c.nome) || atual?.nome == c.nome) return;
    c.status = 'fila';
    c.salvar();
    _fila.add(c);
    notifyListeners();
    _rodar();
  }

  void priorizar(Capitulo c, String k) => _prioridade[c.nome] = k;

  void refazer(Capitulo c, {required bool tudo}) {
    for (final k in c.chaves) {
      final v = c.paginas[k]!;
      if (tudo || v.startsWith('falha') || v == 'pendente') c.paginas[k] = 'pendente';
    }
    enfileirar(c);
  }

  void apagar(Capitulo c) {
    _cancelados.add(c.nome);
    _fila.removeWhere((x) => x.nome == c.nome);
    bib.apagar(c);
    notifyListeners();
  }

  Future<void> _rodar() async {
    if (_rodando) return;
    _rodando = true;
    try {
      while (_fila.isNotEmpty) {
        final c = _fila.removeAt(0);
        atual = c;
        c.status = 'processando';
        c.salvar();
        notifyListeners();
        await _capitulo(c);
        if (!_cancelados.contains(c.nome)) {
          c.status = 'pronto';
          c.salvar();
        }
        cacheTrad.gravar();
        atual = null;
        notifyListeners();
      }
    } finally {
      _rodando = false;
    }
  }

  String? _proxima(Capitulo c) {
    final pend = [for (final k in c.chaves) if (c.paginas[k] == 'pendente' && !_emAndamento.contains('${c.nome}/$k')) k];
    if (pend.isEmpty) return null;
    final p = _prioridade[c.nome];
    if (p != null) {
      final depois = pend.where((k) => k.compareTo(p) >= 0);
      if (depois.isNotEmpty) return depois.first;
    }
    return pend.first;
  }

  Future<void> _capitulo(Capitulo c) async {
    final ocr = LeitorOcr(c.cfg.origem);
    final trad = Tradutor(c.cfg.origem, c.cfg.destino, cacheTrad);
    try {
      await Future.wait([
        for (final t in _trabalhadores)
          () async {
            while (!_cancelados.contains(c.nome)) {
              final k = _proxima(c);
              if (k == null) break;
              _emAndamento.add('${c.nome}/$k');
              try {
                await _pagina(t, c, k, ocr, trad);
              } finally {
                _emAndamento.remove('${c.nome}/$k');
              }
              if (_cancelados.contains(c.nome)) break;
              c.salvar();
              notifyListeners();
            }
          }()
      ]);
    } finally {
      await ocr.fechar();
      await trad.fechar();
    }
  }

  Future<void> _pagina(Trabalhador t, Capitulo c, String k, LeitorOcr ocr, Tradutor trad) async {
    final sw = Stopwatch()..start();
    final pag = _seqPag++;
    var aberta = false;
    try {
      final salvo = c.ocrSalvo(k);
      final ab = await t.abrir(pag, c.orig(k).path, salvo == null);
      aberta = true;
      c.dims[k] = [ab.w, ab.h];
      final linhas = salvo ?? await ocr.ler(ab);
      if (salvo == null) c.salvarOcr(k, linhas);
      final (falas, arte, semTexto) = await t.analisar(pag, linhas, c.cfg);
      var falhouTraducao = false;
      final textos = {...falas, ...arte};
      Map<String, String> trads = {};
      if (textos.isNotEmpty) {
        try {
          if (aviso == null && !await Tradutor.modeloBaixado(c.cfg.origem)) {
            aviso = 'Baixando o idioma (só na 1ª vez, precisa de internet)...';
            notifyListeners();
          }
          trads = await trad.traduzir(textos);
        } catch (e) {
          aviso = 'Tradução indisponível: $e';
          falhouTraducao = true;
        }
        if (aviso != null && !falhouTraducao) aviso = null;
        if (trads.values.where((v) => v.isEmpty).length > textos.length / 2) falhouTraducao = true;
      }
      final desenhos = await t.finalizar(pag, trads);
      final camadas = await desenharCamadas(desenhos);
      final nomes = await t.compor(pag, camadas, c.dir.path, k, 90);
      aberta = false;
      c.tiles[k] = nomes.length;
      c.versao[k] = (c.versao[k] ?? 0) + 1;
      c.paginas[k] = linhas.isEmpty || semTexto ? 'sem_texto' : (falhouTraducao ? 'falha_traducao' : 'ok');
      tempos.add(sw.elapsedMilliseconds);
      if (tempos.length > 50) tempos.removeAt(0);
    } catch (e) {
      debugPrint('página $k: $e');
      if (aberta) await t.descartar(pag);
      c.paginas[k] = c.dims[k] == null ? 'falha_ocr' : 'falha_traducao';
      // mostra o original no lugar
      try {
        final p2 = _seqPag++;
        await t.abrir(p2, c.orig(k).path, false);
        c.tiles[k] = (await t.compor(p2, const [], c.dir.path, k, 90)).length;
        c.versao[k] = (c.versao[k] ?? 0) + 1;
      } catch (_) {}
    }
  }

  double? get msPorPagina => tempos.isEmpty ? null : tempos.reduce((a, b) => a + b) / tempos.length;

  Future<File> exportar(Capitulo c) async => bib.exportarCbz(c, await getTemporaryDirectory());
}

final processador = Processador();
