// Isolate de trabalho: segura a página decodificada entre as etapas e faz
// todo o processamento pesado (OpenCV + motor em Dart compilado). A thread
// da interface nunca toca em pixel.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:opencv_core/opencv.dart' as cv;

import '../nucleo/dicionario.dart';
import '../nucleo/fonte.dart';
import '../nucleo/imagem.dart';
import '../nucleo/emenda.dart';
import '../nucleo/letra.dart';
import '../nucleo/mascara.dart';
import '../nucleo/modelos.dart';
import '../nucleo/motor.dart';
import '../nucleo/repescagem.dart';
import 'processador.dart' show Trilha;

/// Largura máxima da imagem que vai ao OCR (texto de mangá continua legível).
const larguraOcr = 1600;

/// Altura máxima de cada faixa enviada ao OCR (na escala do OCR).
const alturaFaixaOcr = 2400;

/// Altura máxima de cada arquivo de saída (textura da GPU no leitor).
const alturaTile = 4000;

class FaixaOcr {
  final int y0;
  final double escala;
  final int w, h;
  final Uint8List rgba;
  FaixaOcr(this.y0, this.escala, this.w, this.h, this.rgba);
}

/// Mosaicos (faixas com escala 1: as linhas lidas saem em px do mosaico) e trechos.
class Repescagem {
  final List<FaixaOcr> mosaicos;
  final List<Trecho> trechos;
  Repescagem(this.mosaicos, this.trechos);

  /// Linhas lidas em cada mosaico -> linhas na página, uma lista por trecho.
  List<List<Linha>> devolver(List<List<Linha>> lidas) {
    final res = [for (final _ in trechos) <Linha>[]];
    for (var m = 0; m < lidas.length; m++) {
      for (final l in lidas[m]) {
        final cy = (l.y1 + l.y2) / 2;
        for (var i = 0; i < trechos.length; i++) {
          final t = trechos[i];
          final (x1, y1, x2, y2) = t.caixa;
          if (t.mosaico != m || cy < t.topo || cy >= t.topo + (y2 - y1) * t.fator) continue;
          res[i].add(Linha(x1 + (l.x1 - t.esquerda) / t.fator, y1 + (l.y1 - t.topo) / t.fator,
              x1 + (l.x2 - t.esquerda) / t.fator, y1 + (l.y2 - t.topo) / t.fator, l.texto, l.conf));
          break;
        }
      }
    }
    return res;
  }
}

class Aberta {
  final int w, h;
  final List<FaixaOcr> faixas;
  Aberta(this.w, this.h, this.faixas);
}

/// Cliente de um isolate de trabalho (cada comando é de uma página; várias abertas ao mesmo tempo).
class Trabalhador implements Trilha {
  final SendPort _envio;
  final ReceivePort _resp;
  final Isolate _isolate;
  final _pendentes = <int, Completer<Object?>>{};
  var _seq = 0;

  Trabalhador._(this._envio, this._resp, this._isolate) {
    _resp.listen((m) {
      final (int id, Object? valor, String? erro) = m as (int, Object?, String?);
      final c = _pendentes.remove(id);
      if (c == null) return;
      erro == null ? c.complete(valor) : c.completeError(StateError(erro));
    });
  }

  static Future<Trabalhador> iniciar(Uint8List fonteTtf) async {
    final inicio = ReceivePort();
    final iso = await Isolate.spawn(_principal, (inicio.sendPort, TransferableTypedData.fromList([fonteTtf])),
        debugName: 'trabalhador');
    final it = StreamIterator(inicio);
    await it.moveNext();
    final envio = it.current as SendPort;
    final resp = ReceivePort();
    envio.send(resp.sendPort);
    return Trabalhador._(envio, resp, iso);
  }

  Future<T> _pedir<T>(String cmd, List<Object?> args) {
    final id = _seq++;
    final c = Completer<Object?>();
    _pendentes[id] = c;
    _envio.send((id, cmd, args));
    return c.future.then((v) => v as T);
  }

  /// Decodifica a página e (se precisar de OCR) prepara as faixas em RGBA.
  @override
  Future<Aberta> abrir(int pag, String caminho, bool precisaOcr, {double? letra, double alvo = 24}) async {
    final r = await _pedir<List>('abrir', [pag, caminho, precisaOcr, letra, alvo]);
    return Aberta(r[0] as int, r[1] as int, _faixasDe(r[2] as List));
  }

  /// Faixas de novo, em outra escala (letra pequena: amplia), da página já aberta.
  @override
  Future<List<FaixaOcr>> faixas(int pag, double? letra, double alvo) async =>
      _faixasDe(await _pedir<List>('faixas', [pag, letra, alvo]));

  /// Trechos suspeitos da página aberta, realçados e ampliados em mosaicos
  /// (poucas chamadas do OCR). Vazio = nada a reler.
  @override
  Future<Repescagem> repescar(int pag, List<Linha> boas, List<Linha> ruins) async {
    final r = await _pedir<List>('repescar', [
      pag,
      [for (final l in boas) l.toJson()],
      [for (final l in ruins) l.toJson()]
    ]);
    return Repescagem(_faixasDe(r[0] as List), [
      for (final t in r[1] as List)
        Trecho((t[0] as int, t[1] as int, t[2] as int, t[3] as int), t[4] as int, t[5] as int, t[6] as int,
            t[7] as double)
    ]);
  }

  static List<FaixaOcr> _faixasDe(List l) => [
        for (final f in l)
          FaixaOcr(f[0] as int, f[1] as double, f[2] as int, f[3] as int,
              (f[4] as TransferableTypedData).materialize().asUint8List())
      ];

  /// Agrupa e monta os originais. Devolve (falas, frases de arte) a traduzir,
  /// se não tem texto e as falas cortadas pela borda.
  @override
  Future<(List<String>, List<String>, bool, List<Borda>)> analisar(int pag, List<Linha> linhas, Config cfg) async {
    final r = await _pedir<List>('analisar', [pag, [for (final l in linhas) l.toJson()], cfg.toJson()]);
    return (
      (r[0] as List).cast<String>(),
      (r[1] as List).cast<String>(),
      r[2] as bool,
      [for (final b in r[3] as List) Borda.fromJson(b as List)]
    );
  }

  @override
  Future<List<Desenho>> finalizar(int pag, Map<String, String> traducoes) async {
    final r = await _pedir<List>('finalizar', [pag, traducoes]);
    return [for (final d in r) _desenhoDe(d as List)];
  }

  /// Aplica as camadas de texto, grava os tiles JPEG e libera a página.
  @override
  Future<List<String>> compor(int pag, List<Camada> camadas, String pasta, String chave, int qualidade) async {
    final r = await _pedir<List>('compor', [
      pag,
      [for (final c in camadas) [c.x, c.y, c.w, c.h, TransferableTypedData.fromList([c.rgba])]],
      pasta,
      chave,
      qualidade
    ]);
    return r.cast<String>();
  }

  @override
  Future<void> descartar(int pag) => _pedir<Object?>('descartar', [pag]);

  @override
  Future<void> carregarDicionario(String idioma, Uint8List palavras) =>
      _pedir<Object?>('dicionario', [idioma, TransferableTypedData.fromList([palavras])]);

  void fechar() {
    _isolate.kill(priority: Isolate.immediate);
    _resp.close();
  }
}

List<Object?> _desenhoParaLista(Desenho d) => [
      d.tam, d.borda, d.linhas, [for (final c in d.centros) [c.$1, c.$2]], d.corTexto, d.corBorda,
      d.elipse, d.corElipse, d.contornoElipse
    ];

Desenho _desenhoDe(List d) => Desenho(
      d[0] as int,
      d[1] as int,
      (d[2] as List).cast<String>(),
      [for (final c in d[3] as List) ((c[0] as num).toDouble(), (c[1] as num).toDouble())],
      (d[4] as List).cast<int>(),
      (d[5] as List).cast<int>(),
      (d[6] as List?)?.cast<double>(),
      (d[7] as List?)?.cast<int>(),
      (d[8] as List?)?.cast<int>(),
    );

// ------------------------------------------------------------- lado do isolate

class _Pagina {
  final Img img;
  Analise? analise;
  _Pagina(this.img);
}

Future<void> _principal((SendPort, TransferableTypedData) ini) async {
  final (inicio, ttf) = ini;
  final cmds = ReceivePort();
  inicio.send(cmds.sendPort);
  final medidor = Medidor.deTtf(ttf.materialize().asUint8List());
  inpaintPadrao = _inpaintOpencv;
  final paginas = <int, _Pagina>{};
  final dicionarios = <String, Dicionario>{};
  SendPort? resp;
  await for (final m in cmds) {
    if (m is SendPort) {
      resp = m;
      continue;
    }
    final (int id, String cmd, List<Object?> a) = m as (int, String, List<Object?>);
    try {
      final valor = switch (cmd) {
        'abrir' => _abrir(paginas, a[0] as int, a[1] as String, a[2] as bool, a[3] as double?, a[4] as double),
        'faixas' => _faixas(paginas[a[0] as int]!.img, a[1] as double?, a[2] as double),
        'repescar' => _repescar(paginas[a[0] as int]!.img, a[1] as List, a[2] as List),
        'analisar' => _analisar(paginas[a[0] as int]!, a[1] as List, a[2] as Map, dicionarios),
        'dicionario' => dicionarios[a[0] as String] =
            Dicionario((a[1] as TransferableTypedData).materialize().asUint8List()),
        'finalizar' => [
            for (final d in finalizar(paginas[a[0] as int]!.analise!, (a[1] as Map).cast<String, String>(), medidor))
              _desenhoParaLista(d)
          ],
        'compor' => _compor(paginas.remove(a[0] as int)!, a[1] as List, a[2] as String, a[3] as String, a[4] as int),
        'descartar' => paginas.remove(a[0] as int) == null ? null : null,
        _ => throw ArgumentError(cmd),
      };
      resp!.send((id, valor, null));
    } catch (e, st) {
      resp!.send((id, null, '$e\n$st'));
    }
  }
}

List<Object?> _abrir(Map<int, _Pagina> paginas, int pag, String caminho, bool precisaOcr, double? letra, double alvo) {
  final img = decodificar(File(caminho).readAsBytesSync());
  paginas[pag] = _Pagina(img);
  return [img.w, img.h, precisaOcr ? _faixas(img, letra, alvo) : const []];
}

/// Faixas com conteúdo, em RGBA, na escala do OCR ([escalaOcr]: reduz página
/// larga, amplia letra miúda com bicúbica).
List<Object?> _faixas(Img img, double? letra, double alvoPx) {
  final escala = escalaOcr(img.w, letra, alvoPx, larguraMax: larguraOcr);
  final faixas = <List<Object?>>[];
  for (final (a, b) in faixasDeConteudo(img, (alturaFaixaOcr / escala).floor())) {
    final rec = cv.Mat.zeros(b - a, img.w, cv.MatType.CV_8UC3);
    rec.data.setRange(0, (b - a) * img.w * 3, img.px, a * img.w * 3);
    var alvo = rec;
    if (escala != 1.0) {
      alvo = cv.resize(rec, ((img.w * escala).round(), ((b - a) * escala).round()),
          interpolation: escala < 1.0 ? cv.INTER_AREA : cv.INTER_CUBIC);
    }
    final rgba = cv.cvtColor(alvo, cv.COLOR_RGB2RGBA);
    // fromList já copia da memória nativa (antes de liberar o Mat): sem cópia extra
    faixas.add([a, escala, rgba.cols, rgba.rows, TransferableTypedData.fromList([rgba.data])]);
    for (final m in {rec, alvo, rgba}) {
      m.dispose();
    }
  }
  return faixas;
}

List<Object?> _repescar(Img img, List boas, List ruins) {
  List<Linha> de(List l) => [for (final j in l) Linha.fromJson(j as Map)];
  final pedacos = <Pedaco>[];
  for (final cx in regioesSuspeitas(img, de(boas), de(ruins))) {
    final (cinza, f) = realcarRecorte(img, cx);
    final (x1, y1, x2, y2) = cx;
    final w = x2 - x1, h = y2 - y1;
    if (f == 1.0) {
      pedacos.add(Pedaco(cx, cinza, w, h, f));
      continue;
    }
    final m = cv.Mat.zeros(h, w, cv.MatType.CV_8UC1);
    m.data.setRange(0, w * h, cinza);
    final nw = (w * f).round(), nh = (h * f).round();
    final r = cv.resize(m, (nw, nh), interpolation: cv.INTER_LANCZOS4);
    pedacos.add(Pedaco(cx, Uint8List.fromList(r.data), nw, nh, f));
    m.dispose();
    r.dispose();
  }
  final (mosaicos, trechos) = montarMosaicos(pedacos);
  return [
    [for (final (rgba, w, h) in mosaicos) [0, 1.0, w, h, TransferableTypedData.fromList([rgba])]],
    [for (final t in trechos) [t.caixa.$1, t.caixa.$2, t.caixa.$3, t.caixa.$4, t.mosaico, t.esquerda, t.topo, t.fator]],
  ];
}

List<Object?> _analisar(_Pagina p, List linhas, Map cfg, Map<String, Dicionario> dics) {
  final c = Config.fromJson(cfg);
  final a = analisar(p.img, [for (final l in linhas) Linha.fromJson(l as Map)], c, dic: dics[c.origem]);
  p.analise = a;
  return [a.textosFalas, a.textosArte, a.semTexto, [for (final b in falasNaBorda(a)) b.toJson()]];
}

List<String> _compor(_Pagina p, List camadas, String pasta, String chave, int qualidade) {
  compor(p.img, [
    for (final c in camadas)
      Camada(c[0] as int, c[1] as int, c[2] as int, c[3] as int,
          (c[4] as TransferableTypedData).materialize().asUint8List())
  ]);
  return gravarTiles(p.img, pasta, chave, qualidade);
}

/// Decodifica com OpenCV (nativo): JPEG respeita o EXIF; PNG/WebP com
/// transparência vira fundo branco; 16 bits/cinza viram RGB 8 bits.
Img decodificar(Uint8List bytes) {
  final jpeg = bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
  var m = cv.imdecode(bytes, jpeg ? cv.IMREAD_COLOR : cv.IMREAD_UNCHANGED);
  if (m.isEmpty) throw const FormatException('imagem inválida');
  if (m.type.depth != cv.MatType.CV_8U) {
    m.dispose();
    m = cv.imdecode(bytes, cv.IMREAD_COLOR);
  }
  final ch = m.channels;
  final w = m.cols, h = m.rows;
  final img = Img.vazia(w, h);
  if (ch == 4) {
    final d = m.data;
    for (var i = 0, j = 0; i < w * h; i++, j += 4) {
      final al = d[j + 3];
      // BGRA sobre branco
      img.px[i * 3] = (d[j + 2] * al + 255 * (255 - al)) ~/ 255;
      img.px[i * 3 + 1] = (d[j + 1] * al + 255 * (255 - al)) ~/ 255;
      img.px[i * 3 + 2] = (d[j] * al + 255 * (255 - al)) ~/ 255;
    }
  } else {
    final rgb = cv.cvtColor(m, ch == 1 ? cv.COLOR_GRAY2RGB : cv.COLOR_BGR2RGB);
    img.px.setAll(0, rgb.data);
    rgb.dispose();
  }
  m.dispose();
  return img;
}

/// Grava a página em JPEG, em tiles de até [alturaTile] px (textura da GPU).
List<String> gravarTiles(Img img, String pasta, String chave, int qualidade) {
  final nomes = <String>[];
  final params = cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, qualidade]);
  final n = (img.h / alturaTile).ceil();
  final alt = (img.h / n).ceil(); // tiles de altura parecida
  for (var i = 0, y = 0; y < img.h; i++, y += alt) {
    final h = math.min(alt, img.h - y);
    final m = cv.Mat.zeros(h, img.w, cv.MatType.CV_8UC3);
    m.data.setRange(0, h * img.w * 3, img.px, y * img.w * 3);
    final bgr = cv.cvtColor(m, cv.COLOR_RGB2BGR);
    final (ok, jpg) = cv.imencode('.jpg', bgr, params: params);
    m.dispose();
    bgr.dispose();
    if (!ok) throw StateError('falha ao codificar JPEG');
    final nome = '${chave}_$i.jpg';
    final tmp = File('$pasta/$nome.tmp')..writeAsBytesSync(jpg, flush: true);
    tmp.renameSync('$pasta/$nome');
    nomes.add(nome);
  }
  params.dispose();
  // partes velhas de uma versão anterior com mais tiles
  for (var i = nomes.length;; i++) {
    final f = File('$pasta/${chave}_$i.jpg');
    if (!f.existsSync()) break;
    f.deleteSync();
  }
  return nomes;
}

void _inpaintOpencv(Img rec, Mascara m) {
  final src = cv.Mat.zeros(rec.h, rec.w, cv.MatType.CV_8UC3);
  src.data.setAll(0, rec.px);
  final mk = cv.Mat.zeros(rec.h, rec.w, cv.MatType.CV_8UC1);
  final md = mk.data;
  for (var i = 0; i < m.d.length; i++) {
    md[i] = m.d[i] != 0 ? 255 : 0;
  }
  final out = cv.inpaint(src, mk, 3, cv.INPAINT_TELEA);
  rec.px.setAll(0, out.data);
  for (final x in [src, mk, out]) {
    x.dispose();
  }
}
