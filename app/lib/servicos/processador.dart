// Esteira de processamento: N trilhas (isolates) em paralelo; cada página
// passa por abrir (isolate) -> OCR (ML Kit, nativo) -> analisar (isolate) ->
// traduzir (online escolhido ou ML Kit) -> encaixar (isolate) -> texto (GPU) -> gravar
// (isolate). Enquanto uma página espera o OCR, outra está sendo processada.
// Páginas na tela passam na frente.
//
// Tudo que depende do aparelho fica atrás de [Ambiente], para os testes
// automatizados rodarem a esteira inteira com peças falsas.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../dados/biblioteca.dart';
import '../dados/indice.dart';
import '../dados/pacote.dart';
import '../dados/perfil.dart';
import '../dados/preferencias.dart';
import '../nucleo/emenda.dart';
import '../nucleo/letra.dart';
import '../nucleo/modelos.dart';
import '../nucleo/motor.dart';
import '../nucleo/repescagem.dart';
import '../nucleo/texto.dart';
import 'compartilhar/cliente.dart';
import 'compartilhar/servidor.dart';
import 'ocr.dart';
import 'render.dart';
import 'trabalhador.dart';
import 'tradutor.dart';

/// Uma trilha de trabalho (um isolate): um comando por vez, várias páginas abertas.
abstract class Trilha {
  /// [letra]: altura típica da letra (px na original), se conhecida; [alvo]:
  /// altura que o OCR precisa ([alvoLetra]).
  Future<Aberta> abrir(int pag, String caminho, bool precisaOcr, {double? letra, double alvo = 24});

  /// Faixas do OCR de novo, em outra escala, da página já aberta.
  Future<List<FaixaOcr>> faixas(int pag, double? letra, double alvo);

  /// Trechos que a 1ª leitura perdeu ou leu como lixo, realçados e ampliados.
  Future<Repescagem> repescar(int pag, List<Linha> boas, List<Linha> ruins);
  Future<(List<String>, List<String>, bool, List<Borda>)> analisar(int pag, List<Linha> linhas, Config cfg);
  Future<List<Desenho>> finalizar(int pag, Map<String, String> traducoes);
  Future<List<String>> compor(int pag, List<Camada> camadas, String pasta, String chave, int qualidade);
  Future<void> descartar(int pag);

  /// Palavras do idioma de origem (correção do OCR). Enviado uma vez.
  Future<void> carregarDicionario(String idioma, Uint8List palavras);
}

abstract class Ocr {
  Future<List<Linha>> ler(Aberta pagina);
  Future<void> fechar();
}

/// O que a esteira precisa do aparelho.
abstract class Ambiente {
  Future<Directory> pastaDados();
  Future<Directory> pastaTemporaria();
  Future<List<Trilha>> criarTrilhas();
  Ocr criarOcr(String idioma);
  Tradutor criarTradutor(String de, String para, CacheTraducao cache, List<MotorTraducao> online);
  Preferencias criarPreferencias(Directory dados);

  /// Relógio (falso nos testes das estatísticas).
  DateTime agora();
  Future<List<Camada>> desenhar(List<Desenho> desenhos);

  /// Lista de palavras do idioma (bytes, uma por linha), ou null se não houver.
  Future<Uint8List?> dicionario(String idioma);
}

class AmbienteReal implements Ambiente {
  /// Quantos isolates: 1 por ~3 núcleos, entre 1 e 3 (memória de celular barato).
  static int get paralelo => math.max(1, math.min(3, Platform.numberOfProcessors ~/ 3));

  @override
  Future<Directory> pastaDados() => getApplicationDocumentsDirectory();
  @override
  Future<Directory> pastaTemporaria() => getTemporaryDirectory();
  @override
  Future<List<Trilha>> criarTrilhas() async {
    final ttf = (await rootBundle.load('assets/fontes/ComicNeue-Bold.ttf')).buffer.asUint8List();
    return [for (var i = 0; i < paralelo; i++) await Trabalhador.iniciar(Uint8List.fromList(ttf))];
  }

  @override
  Ocr criarOcr(String idioma) => LeitorOcr(idioma);
  @override
  Tradutor criarTradutor(String de, String para, CacheTraducao cache, List<MotorTraducao> online) =>
      Tradutor(de, para, cache, online: online);
  @override
  Preferencias criarPreferencias(Directory dados) => Preferencias(File('${dados.path}/tradutores.json'), CofreSeguro());
  @override
  DateTime agora() => DateTime.now();
  @override
  Future<List<Camada>> desenhar(List<Desenho> desenhos) => desenharCamadas(desenhos);

  @override
  Future<Uint8List?> dicionario(String idioma) async {
    if (idioma != 'en') return null;
    final gz = await rootBundle.load('assets/dicionario/ingles.txt.gz');
    return Uint8List.fromList(gzip.decode(gz.buffer.asUint8List()));
  }
}

class Processador extends ChangeNotifier {
  final Ambiente ambiente;
  Processador([Ambiente? ambiente]) : ambiente = ambiente ?? AmbienteReal();

  late final Biblioteca bib;
  late final CacheTraducao cacheTrad;
  late final Preferencias prefs;
  late final Perfil perfil;
  late final Eventos eventos;
  late final List<Trilha> _trilhas;
  final _fila = <Capitulo>[];
  Capitulo? atual;
  String? aviso; // ex.: baixando o idioma, tradutor indisponível
  final _prioridade = <String, String>{}; // capítulo -> página na tela
  final _emAndamento = <String>{};
  final _refazerDepois = <String>{}; // refazer pedido com a página em andamento
  final _cancelados = <String>{};
  var _seqPag = 0;
  Future<void>? _rodando;
  final tempos = <int>[]; // ms por página (para mostrar a velocidade)

  /// ms por etapa (abrir, ocr, analisar, traduzir, finalizar, desenhar, compor),
  /// últimas 50 páginas: mostra onde o tempo vai (teste de integração).
  final etapas = <String, List<int>>{};

  /// Páginas em andamento ao mesmo tempo em cada trilha.
  static const paginasPorTrilha = 2;

  /// Teto de pixels das páginas em andamento (memória do celular barato: ~10
  /// bytes por pixel entre imagem, máscaras e faixas do OCR). Página comum
  /// (≤ 3 MP) não chega perto; tira de webtoon espera a vez. Uma página maior
  /// que o teto roda sozinha.
  static const pixelsEmAndamento = 24000000;
  final _orcamento = _Orcamento(pixelsEmAndamento);

  int _pixelsDe(Capitulo c, String k) {
    final d = c.dims[k];
    return d == null ? 0 : d[0] * d[1];
  }

  void _medir(String etapa, Stopwatch sw) {
    final l = etapas.putIfAbsent(etapa, () => []);
    l.add(sw.elapsedMilliseconds);
    if (l.length > 50) l.removeAt(0);
    sw.reset();
  }

  /// Média por etapa, ex.: "ocr 420 ms · analisar 900 ms".
  String resumoEtapas() => [
        for (final e in etapas.entries)
          if (e.value.isNotEmpty) '${e.key} ${e.value.reduce((a, b) => a + b) ~/ e.value.length} ms'
      ].join(' · ');

  int get paralelo => _trilhas.length;

  Future<void> iniciar() async {
    final dados = await ambiente.pastaDados();
    bib = Biblioteca(Directory('${dados.path}/biblioteca'))..limparRestos();
    cacheTrad = CacheTraducao(File('${dados.path}/cache_traducao.jsonl'));
    prefs = ambiente.criarPreferencias(dados);
    perfil = Perfil(dados, agora: ambiente.agora);
    eventos = Eventos(File('${dados.path}/eventos.jsonl'), agora: ambiente.agora);
    _trilhas = await ambiente.criarTrilhas();
    // lixeira: o que passou de 30 dias sai de vez
    bib.apagarDeVez(bib.indice.vencidos());
    // capítulos interrompidos (app fechado no meio) continuam sozinhos
    for (final c in ordenarCapitulos(bib.visiveis(), 'data')) {
      if (c.ativo) enfileirar(c);
    }
  }

  /// Reordena as páginas de um capítulo parado. Devolve o critério usado.
  String reordenarPaginas(Capitulo c, String modo) {
    if (c.ativo) throw StateError('espere o capítulo terminar de traduzir');
    final usado = bib.reordenarPaginas(c, modo);
    notifyListeners();
    return usado;
  }

  /// Muda o critério de ordem da lista (salvo) e atualiza as telas.
  void mudarOrdem(String modo) {
    bib.ordem = modo;
    notifyListeners();
  }

  /// Termina quando a fila esvaziar (usado pelos testes).
  Future<void> ocioso() async {
    while (_rodando != null) {
      await _rodando;
    }
  }

  void enfileirar(Capitulo c) {
    _cancelados.remove(c.nome);
    if (_fila.any((x) => x.nome == c.nome) || atual?.nome == c.nome) return;
    c.status = 'fila';
    c.salvar();
    _fila.add(c);
    notifyListeners();
    _rodando ??= _rodar().whenComplete(() => _rodando = null);
  }

  void priorizar(Capitulo c, String k) => _prioridade[c.nome] = k;

  void refazer(Capitulo c, {required bool tudo}) {
    if (tudo) c.alerta = ''; // volta se o problema continuar
    for (final k in c.chaves) {
      final v = c.paginas[k]!;
      if (tudo || v.startsWith('falha') || v == 'pendente') {
        c.paginas[k] = 'pendente';
        // em andamento: o fim dela marcaria "pronta" por cima do pedido
        if (_emAndamento.contains('${c.nome}/$k')) _refazerDepois.add('${c.nome}/$k');
      }
    }
    enfileirar(c);
  }

  /// Muda pastas/favoritos (o índice grava) e atualiza as telas.
  void organizar(void Function(Indice i) f) {
    f(bib.indice);
    notifyListeners();
  }

  void favoritar(Iterable<String> nomes, bool fav) {
    bib.indice.favoritar(nomes, fav);
    if (fav) {
      for (final n in nomes) {
        eventos.registrar('favoritado', n);
      }
    }
    notifyListeners();
  }

  final _vistas = <String, Set<String>>{};

  /// Página [k] apareceu no leitor. Viu ≥ 90% das páginas = capítulo lido
  /// (conta uma vez por capítulo).
  void marcarVista(Capitulo c, String k) {
    final vs = _vistas.putIfAbsent(c.nome, () => {})..add(k);
    final total = c.paginas.length;
    if (total > 0 && vs.length >= 0.9 * total && !eventos.tem('lido', c.nome)) {
      eventos.registrar('lido', c.nome, paginas: total);
    }
  }

  /// Capítulos (e pastas, com o que houver dentro) para a lixeira: somem da
  /// lista e a tradução deles para; nada é apagado do aparelho ainda.
  void paraLixeira({Iterable<String> capitulos = const [], Iterable<String> pastas = const []}) {
    final nomes = {...capitulos, for (final p in pastas) ...bib.indice.capitulosEm(p)};
    for (final n in nomes) {
      _cancelados.add(n);
      _fila.removeWhere((x) => x.nome == n);
      final c = bib.capitulo(n);
      if (c != null && c.ativo) {
        c.status = 'pronto'; // páginas que faltam ficam 'pendente' até restaurar
        c.salvar();
      }
    }
    bib.indice.paraLixeira(capitulos: capitulos, pastasIds: pastas);
    notifyListeners();
  }

  /// Tira da lixeira; o que tinha ficado no meio volta para a fila.
  void restaurar(Iterable<String> nomes) {
    bib.indice.restaurar(nomes);
    for (final n in nomes) {
      final c = bib.capitulo(n);
      if (c != null && c.paginas.values.contains('pendente')) enfileirar(c);
    }
    notifyListeners();
  }

  /// Apaga de vez [nomes] (padrão: a lixeira toda).
  void esvaziarLixeira([Iterable<String>? nomes]) {
    bib.apagarDeVez((nomes ?? bib.indice.lixeira).toList());
    notifyListeners();
  }

  /// .zip da pasta (subpastas, um .cbz por capítulo).
  Future<File> exportarPasta(String id, {bool pacote = false}) async {
    final f = await bib.exportarZipPasta(id, await ambiente.pastaTemporaria(), pacote: pacote);
    for (final n in bib.indice.capitulosEm(id)) {
      eventos.registrar('compartilhado', n);
    }
    return f;
  }

  void apagar(Capitulo c) {
    _cancelados.add(c.nome);
    _fila.removeWhere((x) => x.nome == c.nome);
    bib.apagar(c);
    notifyListeners();
  }

  Future<void> _rodar() async {
    while (_fila.isNotEmpty) {
      final c = _fila.removeAt(0);
      atual = c;
      c.status = 'processando';
      c.salvar();
      notifyListeners();
      await _capitulo(c);
      if (!_cancelados.contains(c.nome)) {
        // páginas que voltaram a 'pendente' durante o processamento (refazer)
        c.status = c.paginas.values.contains('pendente') ? 'fila' : 'pronto';
        c.salvar();
        if (c.status == 'pronto' && !eventos.tem('traduzido', c.nome)) {
          eventos.registrar('traduzido', c.nome, paginas: c.paginas.values.where(estadosProntos.contains).length);
        }
        if (c.status == 'fila') _fila.add(c);
      }
      cacheTrad.gravar();
      atual = null;
      notifyListeners();
    }
  }

  String? _proxima(Capitulo c) {
    final pend = [
      for (final k in c.chaves)
        if (c.paginas[k] == 'pendente' && !_emAndamento.contains('${c.nome}/$k')) k
    ];
    if (pend.isEmpty) return null;
    final p = _prioridade[c.nome];
    if (p != null) {
      final depois = pend.where((k) => k.compareTo(p) >= 0);
      if (depois.isNotEmpty) return depois.first;
    }
    return pend.first;
  }

  final _dicionariosEnviados = <String>{};

  Future<void> _capitulo(Capitulo c) async {
    final idioma = c.cfg.origem;
    if (!_dicionariosEnviados.contains(idioma)) {
      final palavras = await ambiente.dicionario(idioma);
      if (palavras != null) {
        await Future.wait([for (final t in _trilhas) t.carregarDicionario(idioma, palavras)]);
      }
      _dicionariosEnviados.add(idioma);
    }
    final ocr = ambiente.criarOcr(c.cfg.origem);
    var online = <MotorTraducao>[];
    try {
      online = await prefs.motores(c.cfg.tradutor, c.cfg.origem, c.cfg.destino);
    } catch (e) {
      _avisar('Não consegui ler as chaves dos tradutores (${mensagemDeErro(e)}); usando o do aparelho');
    }
    final trad = ambiente.criarTradutor(c.cfg.origem, c.cfg.destino, cacheTrad, online);
    final em = _Emendas();
    try {
      // [paginasPorTrilha] páginas por trilha: enquanto uma espera o OCR (nativo)
      // ou a tradução (rede), a outra usa o isolate. Nenhum isolate a mais.
      await Future.wait([
        for (final t in _trilhas)
          for (var j = 0; j < paginasPorTrilha; j++)
          () async {
            while (!_cancelados.contains(c.nome)) {
              final k = _proxima(c);
              if (k == null) break;
              await _rodarPagina(t, c, k, ocr, trad, em);
              if (_cancelados.contains(c.nome)) break;
            }
          }()
      ]);
      // páginas puxadas por uma vizinha (balão cortado) que ainda não acabaram
      while (em.puxadas.isNotEmpty) {
        await em.puxadas.removeLast();
      }
    } finally {
      await ocr.fechar();
      await trad.fechar();
    }
  }

  Future<void> _rodarPagina(Trilha t, Capitulo c, String k, Ocr ocr, Tradutor trad, _Emendas em,
      {bool puxada = false}) async {
    _emAndamento.add('${c.nome}/$k');
    // página gigante (webtoon) espera a vez; a puxada por uma vizinha não
    // (a vizinha já segura a parte dela e espera esta)
    final px = puxada ? 0 : _pixelsDe(c, k);
    await _orcamento.reservar(px);
    try {
      await _pagina(t, c, k, ocr, trad, em, puxada: puxada);
    } finally {
      _orcamento.liberar(px);
      _emAndamento.remove('${c.nome}/$k');
      // pediram refazer enquanto ela era feita: volta para a fila
      if (_refazerDepois.remove('${c.nome}/$k')) c.paginas[k] = 'pendente';
    }
    if (_cancelados.contains(c.nome)) return;
    c.salvar();
    notifyListeners();
  }

  Future<void> _pagina(Trilha t, Capitulo c, String k, Ocr ocr, Tradutor trad, _Emendas em,
      {bool puxada = false}) async {
    em.iniciadas.add(k);
    em.recomecar(k); // a mesma página de novo nesta rodada (refazer no meio)
    final ch = c.chaves, i = ch.indexOf(k);
    final anterior = i > 0 ? ch[i - 1] : null, seguinte = i >= 0 && i + 1 < ch.length ? ch[i + 1] : null;
    final sw = Stopwatch()..start();
    final pag = _seqPag++;
    var aberta = false;
    var etapa = 'falha_ocr'; // estado se algo der errado antes da tradução
    try {
      final se = Stopwatch()..start();
      final salvo = c.ocrSalvo(k);
      final alvo = alvoLetra(c.cfg.origem);
      final ab = await t.abrir(pag, c.orig(k).path, salvo == null, letra: _letra[c.nome], alvo: alvo);
      aberta = true;
      _medir('abrir', se);
      c.dims[k] = [ab.w, ab.h];
      var linhas = salvo ?? await ocr.ler(ab);
      if (salvo == null) {
        linhas = await _ampliarSePreciso(t, pag, c, ab, linhas, ocr, alvo);
        _medir('ocr', se);
        linhas = await _repescar(t, pag, c, ab, linhas, ocr);
        _medir('repescar', se);
        c.salvarOcr(k, linhas);
      }
      _conferirLeitura(c, k, ab.w, linhas);
      etapa = 'falha_traducao';
      se.reset();
      final (falas, arte, semTexto, bordas) = await t.analisar(pag, linhas, c.cfg);
      _medir('analisar', se);
      if (!em.borda(k).isCompleted) em.borda(k).complete(bordas); // antes de esperar: a vizinha nunca trava
      final textos = {...falas, ...arte};
      // metade de baixo de um balão cortado: vem traduzida pela página de cima
      var recebidas = const <String, String>{};
      if (anterior != null && bordas.any((b) => !b.embaixo) && em.iniciadas.contains(anterior)) {
        recebidas = await em.parte(k).future.timeout(const Duration(minutes: 3), onTimeout: () => const {});
        textos.removeAll(recebidas.keys);
      }
      // metade de cima: junta com a de baixo da seguinte e traduz como uma frase
      var pares = const <(Borda, Borda)>[];
      if (seguinte != null && bordas.any((b) => b.embaixo)) {
        if (!em.iniciadas.contains(seguinte) &&
            !puxada &&
            c.paginas[seguinte] == 'pendente' &&
            !_emAndamento.contains('${c.nome}/$seguinte')) {
          em.puxadas.add(_rodarPagina(t, c, seguinte, ocr, trad, em, puxada: true)); // vizinha ainda na fila: puxa
        }
        if (em.iniciadas.contains(seguinte)) {
          final viz = await em.borda(seguinte).future.timeout(const Duration(minutes: 3), onTimeout: () => const []);
          pares = parear(bordas, viz);
        }
      }
      final juntas = <(Borda, Borda), String>{};
      for (final p in pares) {
        if (!textos.remove(p.$1.texto)) continue;
        final j = juntarFalas(p.$1.texto, p.$2.texto, c.cfg.origem);
        juntas[p] = j;
        textos.add(j);
      }
      var falhouTraducao = false;
      var trads = <String, String>{};
      if (textos.isNotEmpty) {
        try {
          if (trad.offlinePrimeiro && !trad.mesmoIdioma && !await trad.modelos.baixado(c.cfg.origem)) {
            _avisar('Baixando o idioma (só na 1ª vez, precisa de internet)...');
          }
          trads = await trad.traduzir(textos);
          _avisar(trad.aviso);
        } catch (e) {
          _avisar('Tradução indisponível: ${mensagemDeErro(e)}');
          falhouTraducao = true;
        }
        if (trads.values.where((v) => v.isEmpty).length > textos.length / 2) falhouTraducao = true;
        _medir('traduzir', se);
      }
      final paraSeguinte = <String, String>{};
      for (final MapEntry(key: (a, b), value: j) in juntas.entries) {
        final tj = trads.remove(j) ?? '';
        if (tj.isEmpty) {
          trads[a.texto] = '';
          continue; // sem tradução: a de baixo traduz a sua metade sozinha
        }
        final (p1, p2) = repartir(tj, a.texto, b.texto);
        trads[a.texto] = p1;
        paraSeguinte[b.texto] = p2;
      }
      if (seguinte != null && !em.parte(seguinte).isCompleted) em.parte(seguinte).complete(paraSeguinte);
      trads.addAll(recebidas);
      se.reset();
      final desenhos = await t.finalizar(pag, trads);
      _medir('finalizar', se);
      final camadas = await ambiente.desenhar(desenhos);
      _medir('desenhar', se);
      final nomes = await t.compor(pag, camadas, c.dir.path, k, 90);
      _medir('compor', se);
      aberta = false;
      c.tiles[k] = nomes.length;
      c.versao[k] = (c.versao[k] ?? 0) + 1;
      c.paginas[k] = linhas.isEmpty || semTexto ? 'sem_texto' : (falhouTraducao ? 'falha_traducao' : 'ok');
      tempos.add(sw.elapsedMilliseconds);
      if (tempos.length > 50) tempos.removeAt(0);
    } catch (e) {
      debugPrint('página $k: $e');
      if (aberta) {
        try {
          await t.descartar(pag);
        } catch (_) {}
      }
      c.paginas[k] = c.dims[k] == null ? 'falha_ocr' : etapa;
      if (etapa == 'falha_ocr' && aberta) _avisar('Leitura do texto falhou: ${mensagemDeErro(e)}');
      // mostra o original no lugar
      try {
        final p2 = _seqPag++;
        await t.abrir(p2, c.orig(k).path, false);
        c.tiles[k] = (await t.compor(p2, const [], c.dir.path, k, 90)).length;
        c.versao[k] = (c.versao[k] ?? 0) + 1;
      } catch (_) {}
    } finally {
      // falhou no meio: as vizinhas não ficam esperando
      if (!em.borda(k).isCompleted) em.borda(k).complete(const []);
      if (seguinte != null && !em.parte(seguinte).isCompleted) em.parte(seguinte).complete(const {});
    }
  }

  /// Altura típica da letra por capítulo (px na original), da última leitura:
  /// as páginas seguintes já abrem na escala certa (sem ler duas vezes).
  final _letra = <String, double>{};

  /// Letra pequena demais para o OCR na escala usada: lê de novo ampliado e
  /// fica com a leitura que tiver mais texto plausível.
  Future<List<Linha>> _ampliarSePreciso(
      Trilha t, int pag, Capitulo c, Aberta ab, List<Linha> linhas, Ocr ocr, double alvo) async {
    final letra = letraDaLeitura(linhas);
    if (letra == null) return linhas;
    _letra[c.nome] = letra;
    final usada = ab.faixas.isEmpty ? 1.0 : ab.faixas.first.escala;
    if (escalaOcr(ab.w, letra, alvo, larguraMax: larguraOcr) <= usada * 1.15) return linhas;
    final outra = await ocr.ler(Aberta(ab.w, ab.h, await t.faixas(pag, letra, alvo)));
    final idioma = c.cfg.origem;
    return pontosLeitura(outra, idioma) > pontosLeitura(linhas, idioma) ? outra : linhas;
  }

  /// 2ª passada só nos trechos suspeitos (no máx. 12, em mosaicos: poucas
  /// chamadas do OCR). Falhou? Fica a 1ª leitura.
  Future<List<Linha>> _repescar(Trilha t, int pag, Capitulo c, Aberta ab, List<Linha> linhas, Ocr ocr) async {
    final idioma = c.cfg.origem;
    try {
      final (boas, ruins) = separarLeituras(linhas, idioma);
      final r = await t.repescar(pag, boas, ruins);
      if (r.trechos.isEmpty) return linhas;
      final lidas = [for (final m in r.mosaicos) await ocr.ler(Aberta(m.w, m.h, [m]))];
      final novas = juntarReleitura(linhas, [for (final x in r.trechos) x.caixa], r.devolver(lidas), idioma);
      return identical(novas, linhas) ? linhas : removerDuplicadas(novas);
    } catch (e) {
      debugPrint('repescagem: $e');
      return linhas;
    }
  }

  /// Abaixo disto (largura da página) as letras ficam pequenas demais para o OCR.
  static const larguraLegivel = 600;

  /// Problemas que só o usuário resolve: idioma do capítulo trocado (o OCR
  /// de outra escrita pula quase tudo) ou página pequena demais.
  void _conferirLeitura(Capitulo c, String k, int largura, List<Linha> linhas) {
    final provavel = escritaProvavel(linhas.map((l) => l.texto));
    final origem = c.cfg.origem;
    if (provavel != null && origem != 'en' && !escritaCombina(origem, provavel)) {
      c.alerta = 'As páginas parecem estar em ${_nomesEscrita[provavel]}, mas o capítulo está como '
          '${idiomas[origem]?.nome ?? origem}: boa parte do texto não foi lida. '
          'Use ⋮ › Idioma original para trocar.';
    } else if (largura < larguraLegivel && c.alerta.isEmpty) {
      c.alerta = 'A página ${int.tryParse(k) ?? k} tem só $largura px de largura: pequena demais para ler '
          'o texto. Use imagens maiores.';
    }
  }

  static const _nomesEscrita = {'ko': 'coreano', 'ja': 'japonês', 'zh': 'chinês'};

  /// Troca o idioma original e refaz tudo, lendo o texto de novo (o OCR
  /// salvo foi feito com a escrita errada).
  void mudarIdioma(Capitulo c, String origem) {
    if (c.ativo) throw StateError('espere o capítulo terminar de traduzir');
    final a = c.cfg;
    c.cfg = Config(origem: origem, destino: a.destino, estilo: a.estilo, sfx: a.sfx, tradutor: a.tradutor);
    final ocr = Directory('${c.dir.path}/ocr');
    if (ocr.existsSync()) ocr.deleteSync(recursive: true);
    refazer(c, tudo: true);
  }

  void _avisar(String? msg) {
    if (aviso == msg) return;
    aviso = msg;
    notifyListeners();
  }

  double? get msPorPagina => tempos.isEmpty ? null : tempos.reduce((a, b) => a + b) / tempos.length;

  /// Importa um pacote do app (.cbz) ou .zip de pacotes; o que ficou com
  /// páginas por traduzir entra na fila.
  Future<ResultadoImportacao> receberPacote(String caminho) async {
    final r = await importarPacote(bib, caminho, podeSubstituir: _podeSubstituir);
    _depoisDeReceber(r);
    return r;
  }

  bool _podeSubstituir(Capitulo c) => !c.ativo && atual?.nome != c.nome;

  void _depoisDeReceber(ResultadoImportacao r) {
    for (final n in [...r.novos, ...r.atualizados]) {
      _vistas.remove(n);
      final c = bib.capitulo(n);
      if (c != null && c.paginas.values.contains('pendente') && !bib.indice.naLixeira(n)) enfileirar(c);
    }
    notifyListeners();
  }

  /// Recebe pelo link de outro aparelho: baixa só o que é novo ou mais
  /// recente ([plano] já calculado por [planejar]) e aplica a lixeira de lá.
  /// [progresso]: (capítulo, índice, total, fração do download).
  Future<ResultadoImportacao> sincronizar(Uri link, PlanoSincronia plano,
      {ClienteCompartilhar? cliente,
      void Function(String nome, int i, int total, double? fracao)? progresso,
      bool Function()? cancelado}) async {
    final cli = cliente ?? ClienteCompartilhar();
    final r = ResultadoImportacao();
    final tmp = (await ambiente.pastaTemporaria()).createTempSync('receber_');
    try {
      final lista = plano.baixar;
      for (final (i, c) in lista.indexed) {
        if (cancelado?.call() ?? false) break;
        final f = File('${tmp.path}/${c.id}.cbz');
        progresso?.call(c.nome, i, lista.length, 0);
        try {
          await cli.baixar(link, c.id, f,
              cancelado: cancelado, progresso: (n, t) => progresso?.call(c.nome, i, lista.length, t == null ? null : n / t));
        } on ErroCompartilhar catch (e) {
          if (cancelado?.call() ?? false) break;
          r.ignorados.add('${c.nome}: ${e.mensagem}');
          if (e.mensagem.startsWith('Não consegui conectar')) break;
          continue;
        }
        final parcial = await importarPacote(bib, f.path, podeSubstituir: _podeSubstituir);
        r.somar(parcial);
        _depoisDeReceber(parcial);
        f.deleteSync();
      }
      if (!(cancelado?.call() ?? false) && plano.paraLixeira.isNotEmpty) paraLixeira(capitulos: plano.paraLixeira);
    } finally {
      tmp.deleteSync(recursive: true);
      if (cliente == null) cli.fechar();
    }
    notifyListeners();
    return r;
  }

  /// Servidor do link na Wi-Fi para [escopo] (a tela inicia e para).
  Future<ServidorCompartilhar> servidor(Escopo escopo, String titulo) async {
    final s = ServidorCompartilhar(bib, await ambiente.pastaTemporaria(), escopo, titulo: titulo);
    for (final c in s.capitulos()) {
      eventos.registrar('compartilhado', c.nome);
    }
    return s;
  }

  /// .cbz do capítulo: [pacote] = do app (originais e tradutor.json junto).
  Future<File> exportar(Capitulo c, {bool pacote = false}) async {
    final tmp = await ambiente.pastaTemporaria();
    final f = pacote ? await exportarPacote(bib, c, tmp) : await bib.exportarCbz(c, tmp);
    eventos.registrar('compartilhado', c.nome);
    return f;
  }
}

final processador = Processador();

/// Falas cortadas entre páginas vizinhas numa rodada do capítulo. Cada página
/// publica as suas bordas logo depois da análise (antes de esperar qualquer
/// coisa) e a de cima sempre entrega a parte da de baixo (vazia se não houver):
/// ninguém espera em círculo.
class _Emendas {
  final _bordas = <String, Completer<List<Borda>>>{};
  final _partes = <String, Completer<Map<String, String>>>{};

  /// Páginas que começaram nesta rodada (as outras não entram em emenda).
  final iniciadas = <String>{};

  /// Páginas puxadas por uma vizinha (ainda na fila quando ela precisou).
  final puxadas = <Future<void>>[];

  Completer<List<Borda>> borda(String k) => _bordas.putIfAbsent(k, Completer.new);

  /// Página processada de novo na mesma rodada: bordas novas (quem já leu as
  /// antigas não precisa mais delas).
  void recomecar(String k) {
    if (_bordas[k]?.isCompleted ?? false) _bordas.remove(k);
  }
  Completer<Map<String, String>> parte(String k) => _partes.putIfAbsent(k, Completer.new);
}

/// Pixels em andamento: espera enquanto a página não couber (a 1ª sempre cabe).
class _Orcamento {
  final int limite;
  var uso = 0;
  final _espera = <(int, Completer<void>)>[];
  _Orcamento(this.limite);

  Future<void> reservar(int px) {
    if (_espera.isEmpty && (uso == 0 || uso + px <= limite)) {
      uso += px;
      return Future.value();
    }
    final c = Completer<void>();
    _espera.add((px, c));
    return c.future;
  }

  void liberar(int px) {
    uso -= px;
    while (_espera.isNotEmpty && (uso == 0 || uso + _espera.first.$1 <= limite)) {
      final (p, c) = _espera.removeAt(0);
      uso += p;
      c.complete();
    }
  }
}
