// Uma página: analisar -> (tradução fora daqui) -> finalizar -> (texto
// desenhado na GPU fora daqui) -> compor. Dart puro: roda no isolate de
// trabalho e nos testes. Porta de Motor._processar do tradutor_manga.py v3.6.
import 'dart:math' as math;
import 'dart:typed_data';

import 'diagramador.dart';
import 'dicionario.dart';
import 'fonte.dart';
import 'imagem.dart';
import 'mascara.dart';
import 'modelos.dart';
import 'texto.dart';

class Config {
  final String origem, destino, estilo, sfx;

  /// Motor de tradução do capítulo: '' = o padrão das configurações; 'mlkit' = só no aparelho.
  final String tradutor;
  const Config(
      {this.origem = 'ko', this.destino = 'pt', this.estilo = 'auto', this.sfx = 'auto', this.tradutor = ''});
  Map<String, String> toJson() =>
      {'de': origem, 'para': destino, 'estilo': estilo, 'sfx': sfx, if (tradutor.isNotEmpty) 'tradutor': tradutor};
  factory Config.fromJson(Map j) => Config(
      origem: j['de'] ?? 'ko',
      destino: j['para'] ?? 'pt',
      estilo: j['estilo'] ?? 'auto',
      sfx: j['sfx'] ?? 'auto',
      tradutor: j['tradutor'] ?? '');
}

/// O que mandar desenhar (na GPU, no isolate da interface).
class Desenho {
  final int tam, borda;
  final List<String> linhas;
  final List<(double, double)> centros;
  final List<int> corTexto, corBorda;
  final List<double>? elipse; // balão extra: x0,y0,x1,y1
  final List<int>? corElipse, contornoElipse;
  const Desenho(this.tam, this.borda, this.linhas, this.centros, this.corTexto, this.corBorda,
      [this.elipse, this.corElipse, this.contornoElipse]);
}

/// Camada de texto já rasterizada: RGBA não pré-multiplicado.
class Camada {
  final int x, y, w, h;
  final Uint8List rgba;
  const Camada(this.x, this.y, this.w, this.h, this.rgba);
}

class Analise {
  final Img img;
  final Config cfg;
  final List<Linha> linhas;
  final List<Grupo> grupos;
  final Map<Grupo, String> prontas;
  final List<Grupo> falas, frasesArte;
  Analise(this.img, this.cfg, this.linhas, this.grupos, this.prontas, this.falas, this.frasesArte);

  List<String> get textosFalas => [for (final g in falas) g.original];
  List<String> get textosArte => [for (final g in frasesArte) g.original];
  bool get semTexto => grupos.isEmpty;
}

// ---------------------------------------------------------------- faixas p/ OCR

Float32List variacaoLinhas(Img img) {
  final v = Float32List(img.h);
  for (var y = 0; y < img.h; y++) {
    var s = 0.0, q = 0.0;
    var j = y * img.w * 3 + 1; // canal verde
    for (var x = 0; x < img.w; x++, j += 3) {
      final p = img.px[j].toDouble();
      s += p;
      q += p * p;
    }
    final m = s / img.w;
    v[y] = math.sqrt(math.max(0, q / img.w - m * m));
  }
  return v;
}

List<(int, int)> pontosDeCorte(Float32List variacao, int a, int b, int fatia, int sobra) {
  final h = b - a;
  if (h <= fatia) return [(a, b)];
  final out = <(int, int)>[];
  var y = a;
  while (y < b) {
    final alvo = y + fatia;
    if (alvo >= b) {
      out.add((y, b));
      break;
    }
    final ini = math.max(y + fatia ~/ 2, alvo - 250);
    var corte = alvo, menor = double.infinity;
    for (var k = ini; k < alvo; k++) {
      if (variacao[k] < menor) {
        menor = variacao[k];
        corte = k;
      }
    }
    out.add((y, corte));
    y = math.max(y + 1, corte - sobra);
  }
  return out;
}

/// Faixas horizontais com conteúdo (fundo liso do webtoon não vai ao OCR).
List<(int, int)> faixasDeConteudo(Img img, int altMax, {int margem = 24, int vao = 70}) {
  final v = variacaoLinhas(img);
  final bandas = <(int, int)>[];
  int? ini, ant;
  for (var y = 0; y < img.h; y++) {
    if (v[y] <= 6) continue;
    if (ini == null) {
      ini = ant = y;
    } else if (y - ant! > vao) {
      bandas.add((ini, ant + 1));
      ini = y;
    }
    ant = y;
  }
  if (ini == null) return [];
  bandas.add((ini, ant! + 1));
  final juntas = <List<int>>[];
  for (final (a0, b0) in bandas) {
    final a = math.max(0, a0 - margem), b = math.min(img.h, b0 + margem);
    if (juntas.isNotEmpty && a <= juntas.last[1]) {
      juntas.last[1] = math.max(juntas.last[1], b);
    } else {
      juntas.add([a, b]);
    }
  }
  return [
    for (final j in juntas)
      ...(j[1] - j[0] <= altMax ? [(j[0], j[1])] : pontosDeCorte(v, j[0], j[1], altMax - 60, 60))
  ];
}

// ---------------------------------------------------------------- etapas

/// [dic]: palavras do idioma de origem, para corrigir erros do OCR (inglês).
Analise analisar(Img img, List<Linha> lidas, Config cfg, {Dicionario? dic}) {
  final linhas = filtrarRuido(lidas, cfg.origem, img.w, img.h);
  if (linhas.isEmpty) return Analise(img, cfg, linhas, [], {}, [], []);
  var grupos = agrupar(img, linhas);
  for (final g in grupos) {
    g.original = montarOriginal(g, cfg.origem, dic);
  }
  grupos = grupos.where((g) => valeTraduzir(g.original)).toList();
  final prontas = <Grupo, String>{};
  final falas = <Grupo>[], arte = <Grupo>[];
  for (final g in grupos) {
    final sfx = traduzirSfx(g.original, cfg.origem, cfg.destino);
    if (sfx != null && g.tipo == 'liso' && g.linhas.length <= 2) virarArte(img, g);
    if (g.tipo == 'arte' && cfg.sfx == 'manter') continue;
    if (sfx != null && (g.tipo == 'arte' || g.linhas.length == 1)) {
      prontas[g] = sfx;
    } else if (g.tipo == 'arte') {
      if (cfg.sfx == 'traduzir' || pareceFrase(g.original, cfg.origem)) arte.add(g);
    } else {
      falas.add(g);
    }
  }
  return Analise(img, cfg, linhas, grupos, prontas, ordemDeLeitura(falas, cfg.origem), arte);
}

const _cinza = [20, 20, 20], _branco = [255, 255, 255], _preto = [10, 10, 10];

(List<int>, List<int>) coresDoGrupo(Grupo g) {
  if (g.tipo == 'arte') {
    final c = g.corTexto;
    if (c != null && c.reduce(math.max) - c.reduce(math.min) > 80 && lum(c) > 60) return (c, _preto);
    return (_branco, _preto);
  }
  final padrao = lum(g.cor) < 120 ? _branco : _cinza;
  var txt = g.corTexto ?? padrao;
  if ((lum(txt) - lum(g.cor)).abs() < 90) txt = padrao;
  final croma = txt.reduce(math.max) - txt.reduce(math.min);
  if (lum(txt) < 60 && croma < 30) {
    txt = _cinza;
  } else if (lum(txt) > 200 && croma < 30) {
    txt = _branco;
  }
  return (txt, lum(txt) > 128 ? _preto : _branco);
}

/// Fora do balão não há borda que segure o texto: a tradução ocupa no máximo
/// [fatorAreaFora] vezes a área do original (vertical em japonês/chinês vira
/// várias linhas horizontais e cobria o desenho com letra grande).
const fatorAreaFora = 1.6; // na prática ~2x: as quebras de linha sobram espaço

/// Maior tamanho de fonte (px) em que a tradução de [g] cabe nessa área.
int tetoPelaArea(Grupo g, Medidor fonte) {
  final (x1, y1, x2, y2) = g.caixa;
  final porPx = fonte.largura(100, g.traducao) / 100; // largura por px de fonte
  if (porPx <= 0) return 1 << 20;
  return math.sqrt(fatorAreaFora * (x2 - x1) * (y2 - y1) / (porPx * 1.2)).floor();
}

/// Limpa o texto original e planeja o encaixe das traduções.
/// [traducoes]: original -> tradução ("" = deixar o original).
List<Desenho> finalizar(Analise a, Map<String, String> traducoes, Medidor fonte, {FuncInpaint? inpaint}) {
  final img = a.img, W = img.w;
  final diag = Diagramador(fonte);
  final maiusc = a.linhas.where((l) => eMaiusculoTexto(l.texto)).length > a.linhas.length / 2;
  final validos = <Grupo>[];
  for (final g in a.grupos) {
    final t = a.prontas[g] ?? traducoes[g.original] ?? '';
    if (t.isEmpty) continue;
    if (!a.prontas.containsKey(g) && !a.falas.contains(g) && !a.frasesArte.contains(g)) continue;
    g.traducao = fonte.limpar(arrumarTraducao(t, g.original, a.cfg.estilo, maiusc));
    if (g.traducao.trim().isNotEmpty) validos.add(g);
  }
  final corpos = [for (final g in validos) if (g.tipo != 'arte') for (final l in g.linhas) l.corpo];
  final corpoPag = mediana(corpos);
  var tetoFala = W / 22;
  if (corpoPag > 0) tetoFala = math.min(tetoFala, math.max(1.35 * corpoPag, W / 70));
  final tetoArte = corpoPag == 0 ? W / 10 : math.min(W / 10, math.max(3 * corpoPag, W / 30));
  final sminPag = math.max(9, math.min(W, 1600) ~/ 105);
  for (final g in validos) {
    final base = g.tipo == 'arte' ? math.min(g.corpo, tetoArte) : math.min(math.max(g.corpo, 0.9 * corpoPag), tetoFala);
    g.tamanhoMax = math.max(10, fonte.tamanhoParaMaiuscula(base * 1.02));
    if (g.tipo != 'balao') g.tamanhoMax = math.min(g.tamanhoMax, math.max(sminPag, tetoPelaArea(g, fonte)));
  }
  final caixas = [for (final g in validos) (g, g.caixa)];
  final prontos = <Grupo>[];
  for (final g in validos) {
    final r = g.regiao!;
    final copia = img.recorte(r.x0, r.y0, r.x0 + r.area.w, r.y0 + r.area.h);
    final area = r.area.copia();
    try {
      limparGrupo(img, g, inpaint);
      prontos.add(g);
    } catch (_) {
      img.colar(copia, r.x0, r.y0); // um balão ruim não estraga a página
      r.area = area;
    }
  }
  for (final g in prontos) {
    try {
      g.plano = _planejar(diag, g, sminPag, caixas);
    } catch (_) {
      g.plano = null;
    }
  }
  final tams = [for (final g in prontos) if (g.plano != null && g.tipo == 'balao' && !g.plano!.transbordou) g.plano!.tam.toDouble()];
  if (tams.length >= 3) {
    final ref = mediana(tams);
    for (final g in prontos) {
      if (g.tipo == 'arte' || g.plano == null) continue;
      if (g.plano!.tam > ref * 1.3 && g.tamanhoMax > ref * 1.3) {
        g.tamanhoMax = (ref * 1.3).toInt();
        try {
          g.plano = _planejar(diag, g, sminPag, caixas);
        } catch (_) {}
      }
    }
  }
  _semColisoes(diag, prontos, sminPag, caixas);
  final saida = <Desenho>[];
  for (final g in prontos) {
    final p = g.plano;
    if (p == null || p.linhas.isEmpty) continue;
    final (txt, borda) = coresDoGrupo(g);
    if (p.balaoExtra != null && g.tipo == 'balao') {
      saida.add(Desenho(p.tam, 0, p.linhas, p.centros, txt, borda, p.balaoExtra, g.cor,
          lum(g.cor) > 120 ? _cinza : const [235, 235, 235]));
      continue;
    }
    saida.add(Desenho(p.tam, _bordaDe(g, p), p.linhas, p.centros, txt, borda));
  }
  return saida;
}

int _bordaDe(Grupo g, Plano p) => (g.tipo == 'arte' || p.transbordou)
    ? math.max(2, p.tam ~/ 11)
    : (g.tipo == 'liso' ? math.max(1, p.tam ~/ 12) : 0);

bool _cruza(List<double> a, List<double> b) => a[0] < b[2] && b[0] < a[2] && a[1] < b[3] && b[1] < a[3];

/// Cópia da região sem os retângulos [bloqueios] (página). [aberta]: parte
/// da janela inteira em vez da área original (fundo liso em degradê vira
/// uma faixa estreita demais).
Regiao _livre(Regiao r, List<List<double>> bloqueios, {bool aberta = false}) {
  final w = r.area.w, h = r.area.h;
  final a = aberta ? (Mascara(w, h)..d.fillRange(0, w * h, 1)) : r.area.copia();
  for (final b in bloqueios) {
    final x0 = math.max(0, (b[0] - r.x0).floor()), y0 = math.max(0, (b[1] - r.y0).floor());
    final x1 = math.min(w, (b[2] - r.x0).ceil()), y1 = math.min(h, (b[3] - r.y0).ceil());
    for (var y = y0; y < y1; y++) {
      if (x0 < x1) a.d.fillRange(y * w + x0, y * w + x1, 0);
    }
  }
  return Regiao(r.x0, r.y0, a, r.fundo, r.fechada);
}

/// Texto fora de balão não tem borda que o segure: cada um era encaixado
/// sozinho e as traduções de blocos vizinhos se sobrepunham. Encaixa em
/// sequência (balões primeiro, que ficam presos neles): cada texto fora de
/// balão evita o que já foi desenhado e o lugar original dos que faltam;
/// se ainda cruzar, diminui a letra até o mínimo.
void _semColisoes(Diagramador diag, List<Grupo> grupos, int sminPag, List<(Grupo, (int, int, int, int))> caixas) {
  final ordem = [...grupos.where((g) => g.tipo == 'balao'), ...grupos.where((g) => g.tipo != 'balao')];
  final ocupado = <List<double>>[];
  final feitos = <Grupo>{};
  for (final g in ordem) {
    feitos.add(g);
    if (g.plano == null) continue;
    if (g.tipo != 'balao') {
      final folga = math.max(4.0, g.plano!.tam * 0.3);
      final bloqueios = [
        for (final r in ocupado) [r[0] - folga, r[1] - folga, r[2] + folga, r[3] + folga],
        for (final (o, (a, b, c, d)) in caixas)
          if (!feitos.contains(o) && grupos.contains(o)) [a - 2.0, b - 2.0, c + 2.0, d + 2.0],
      ];
      final p = _melhorLivre(diag, g, sminPag, caixas, bloqueios);
      if (p != null) g.plano = p;
    }
    // o bloco inteiro, não linha por linha: senão a última linha de um
    // texto entra por baixo do outro e os dois parecem uma fala só
    ocupado.add(_caixaDe(retangulosDoPlano(g.plano!, diag.fonte, _bordaDe(g, g.plano!))));
  }
}

List<double> _caixaDe(List<List<double>> rs) => [
      rs.map((r) => r[0]).reduce(math.min),
      rs.map((r) => r[1]).reduce(math.min),
      rs.map((r) => r[2]).reduce(math.max),
      rs.map((r) => r[3]).reduce(math.max),
    ];

/// Melhor plano de [g] sem cruzar [bloqueios]: área original e aberta,
/// letra caindo 15% por vez. null = nenhum plano válido (fica o atual).
Plano? _melhorLivre(Diagramador diag, Grupo g, int sminPag, List<(Grupo, (int, int, int, int))> caixas,
    List<List<double>> bloqueios) {
  final original = g.regiao!, tetoOriginal = g.tamanhoMax;
  bool livre(Plano p) {
    final c = _caixaDe(retangulosDoPlano(p, diag.fonte, _bordaDe(g, p)));
    return bloqueios.every((b) => !_cruza(c, b));
  }
  Plano? melhor;
  try {
    for (var teto = tetoOriginal; teto >= 8; teto = (teto * 0.85).floor()) {
      g.tamanhoMax = teto;
      for (final aberta in [false, true]) {
        g.regiao = _livre(original, bloqueios, aberta: aberta);
        final p = _planejar(diag, g, sminPag, caixas);
        if (p.transbordou || !livre(p)) continue;
        // fica a de letra maior: a área original de um fundo em degradê é
        // uma faixa estreita que espremia o texto (11 px, balão extra)
        if (melhor == null || p.tam > melhor.tam) melhor = p;
      }
      if (melhor != null) break;
    }
  } finally {
    g.regiao = original;
    g.tamanhoMax = tetoOriginal;
  }
  return melhor;
}

Plano _planejar(Diagramador diag, Grupo g, int sminPag, List<(Grupo, (int, int, int, int))> caixas) {
  final r = g.regiao!;
  final cx = r.area.caixa();
  final bw = cx == null ? 50 : cx.$3 - cx.$1, bh = cx == null ? 20 : cx.$4 - cx.$2;
  final pad = g.tipo == 'balao' ? math.max(3.0, 0.09 * math.min(bw, bh)) : 2.0;
  var smin = math.min(math.max(sminPag, (g.tamanhoMax * 0.55).toInt()), g.tamanhoMax);
  smin = math.max(8, smin);
  final centros = centrosCandidatos(g);
  var p = diag.encaixar(g.traducao, r, centros, smin, math.max(smin, g.tamanhoMax), pad);
  if (p.transbordou && smin > 7) {
    final smin2 = math.max(7, (smin * 0.7).toInt());
    final p2 = diag.encaixar(g.traducao, r, centros.take(2).toList(), smin2, smin, pad * 0.5);
    if (!p2.transbordou) return p2;
    p = p2;
  }
  final ex = p.balaoExtra;
  if (ex != null) {
    for (final (o, (a, b, c, d)) in caixas) {
      if (!identical(o, g) && a < ex[2] && c > ex[0] && b < ex[3] && d > ex[1]) {
        p.balaoExtra = null;
        break;
      }
    }
  }
  return p;
}

/// Retângulos [x0, y0, x1, y1] que as linhas de um plano ocupam na página
/// (cada linha centrada no seu ponto, altura da linha da fonte, + contorno).
List<List<double>> retangulosDoPlano(Plano p, Medidor fonte, [int borda = 0]) {
  final lh = fonte.alturaLinha(p.tam);
  return [
    for (var i = 0; i < p.linhas.length; i++)
      [
        p.centros[i].$1 - fonte.largura(p.tam, p.linhas[i]) / 2 - borda,
        p.centros[i].$2 - lh / 2 - borda,
        p.centros[i].$1 + fonte.largura(p.tam, p.linhas[i]) / 2 + borda,
        p.centros[i].$2 + lh / 2 + borda,
      ],
    if (p.balaoExtra != null) p.balaoExtra!,
  ];
}

/// Caixa que um texto desenhado ocupa (todas as linhas + balão extra).
List<double> caixaDoDesenho(Desenho d, Medidor fonte) =>
    _caixaDe(retangulosDoPlano(Plano(d.tam, d.linhas, d.centros, false, d.elipse), fonte, d.borda));

/// Aplica as camadas de texto (alfa não pré-multiplicado) sobre a página.
void compor(Img img, List<Camada> camadas) {
  for (final c in camadas) {
    for (var y = 0; y < c.h; y++) {
      final py = c.y + y;
      if (py < 0 || py >= img.h) continue;
      for (var x = 0; x < c.w; x++) {
        final px = c.x + x;
        if (px < 0 || px >= img.w) continue;
        final s = (y * c.w + x) * 4;
        final al = c.rgba[s + 3];
        if (al == 0) continue;
        final d = (py * img.w + px) * 3;
        if (al == 255) {
          img.px[d] = c.rgba[s];
          img.px[d + 1] = c.rgba[s + 1];
          img.px[d + 2] = c.rgba[s + 2];
        } else {
          for (var k = 0; k < 3; k++) {
            img.px[d + k] = (img.px[d + k] * (255 - al) + c.rgba[s + k] * al + 127) ~/ 255;
          }
        }
      }
    }
  }
}
