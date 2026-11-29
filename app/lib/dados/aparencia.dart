// Aparência escolhida (aparencia.json): tema pronto + personalização por cima
// (cor de destaque, fundo, cantos, tamanho do texto) e grade/lista da
// biblioteca. Cores em ARGB (int): sem Flutter aqui, o ThemeData sai de
// ui/tema.dart. Contraste conferido pela fórmula do WCAG.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

class Preset {
  final String id, nome;
  final bool escuro;
  final int destaque, fundo, superficie;
  const Preset(this.id, this.nome, {required this.escuro, required this.destaque, required this.fundo, required this.superficie});
}

const presets = [
  Preset('escuro_rosa', 'Escuro + rosa', escuro: true, destaque: 0xFFE94560, fundo: 0xFF111117, superficie: 0xFF1C1C26),
  Preset('escuro_roxo', 'Escuro + roxo', escuro: true, destaque: 0xFFA48BFF, fundo: 0xFF12101A, superficie: 0xFF1E1A2C),
  Preset('azul_branco', 'Azul + branco', escuro: false, destaque: 0xFF1E5FD0, fundo: 0xFFF5F7FB, superficie: 0xFFFFFFFF),
  Preset('escuro_branco', 'Escuro + branco', escuro: true, destaque: 0xFFECECEC, fundo: 0xFF0E0E0E, superficie: 0xFF1A1A1A),
  Preset('laranja_cinza', 'Laranja + cinza', escuro: true, destaque: 0xFFFF8A1F, fundo: 0xFF141414, superficie: 0xFF222222),
  Preset('verde_escuro', 'Verde + escuro', escuro: true, destaque: 0xFF3DD68C, fundo: 0xFF0F1412, superficie: 0xFF18211C),
  Preset('amoled', 'AMOLED (preto puro)', escuro: true, destaque: 0xFF7AA2FF, fundo: 0xFF000000, superficie: 0xFF0E0E10),
  Preset('papel', 'Papel (claro + rosa)', escuro: false, destaque: 0xFFC2185B, fundo: 0xFFFBF8F3, superficie: 0xFFFFFFFF),
];

/// Cores de destaque oferecidas na personalização.
const coresDestaque = [
  0xFFE94560, 0xFFC2185B, 0xFFA48BFF, 0xFF6750A4, 0xFF1E5FD0, 0xFF7AA2FF, //
  0xFF00ACC1, 0xFF3DD68C, 0xFF2E7D32, 0xFFFFC107, 0xFFFF8A1F, 0xFFECECEC,
];

/// Fundo: o do tema, claro, escuro, preto puro ou seguir o celular.
const fundos = {'tema': 'Do tema', 'claro': 'Claro', 'escuro': 'Escuro', 'preto': 'Preto puro', 'sistema': 'Seguir o celular'};

// ------------------------------------------------------------ contraste (WCAG 2)

double _canal(int c) {
  final v = c / 255;
  return v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}

double luminancia(int argb) =>
    0.2126 * _canal(argb >> 16 & 0xFF) + 0.7152 * _canal(argb >> 8 & 0xFF) + 0.0722 * _canal(argb & 0xFF);

double contraste(int a, int b) {
  final x = luminancia(a), y = luminancia(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// Preto ou branco: o que se lê melhor sobre [fundo] (sempre ≥ 4,5:1).
int textoSobre(int fundo) => contraste(fundo, 0xFFFFFFFF) >= contraste(fundo, 0xFF111111) ? 0xFFFFFFFF : 0xFF111111;

int misturar(int a, int b, double t) {
  int c(int s) => ((a >> s & 0xFF) + ((b >> s & 0xFF) - (a >> s & 0xFF)) * t).round().clamp(0, 255);
  return 0xFF000000 | c(16) << 16 | c(8) << 8 | c(0);
}

/// Clareia (fundo escuro) ou escurece (fundo claro) [cor] até ter pelo menos
/// [minimo]:1 contra [fundo] (ícones e textos na cor de destaque).
int ajustarContraste(int cor, int fundo, {double minimo = 3}) {
  final alvo = luminancia(fundo) < 0.5 ? 0xFFFFFFFF : 0xFF000000;
  var c = cor;
  for (var t = 0.05; contraste(c, fundo) < minimo && t <= 1; t += 0.05) {
    c = misturar(cor, alvo, t);
  }
  return c;
}

// ------------------------------------------------------------ escolha

/// Cores finais (já com a personalização e o contraste ajustado).
class Paleta {
  final bool escuro;
  final int destaque, fundo, superficie, sobreDestaque, texto;
  const Paleta(this.escuro, this.destaque, this.fundo, this.superficie, this.sobreDestaque, this.texto);
}

class Aparencia {
  String preset;
  int? destaque; // null = a do tema
  String fundo; // chave de [fundos]
  bool cantosRetos;
  double escalaTexto; // 0,9 a 1,3
  bool grade; // biblioteca em grade (senão lista)

  Aparencia({this.preset = 'escuro_rosa', this.destaque, this.fundo = 'tema', this.cantosRetos = false,
      this.escalaTexto = 1.0, this.grade = true});

  Preset get base => presets.firstWhere((p) => p.id == preset, orElse: () => presets.first);
  bool get personalizada => destaque != null || fundo != 'tema' || cantosRetos || escalaTexto != 1.0;

  /// Paleta para o modo [escuro] (o fundo 'sistema' pede as duas).
  Paleta paleta({required bool escuro}) {
    final b = base;
    late int f, s;
    if (escuro == b.escuro && fundo != 'preto') {
      f = b.fundo;
      s = b.superficie;
    } else if (escuro) {
      f = fundo == 'preto' ? 0xFF000000 : 0xFF121214;
      s = fundo == 'preto' ? 0xFF0E0E10 : 0xFF1E1E22;
    } else {
      f = 0xFFF6F6F8;
      s = 0xFFFFFFFF;
    }
    final d = ajustarContraste(destaque ?? b.destaque, f);
    return Paleta(escuro, d, f, s, textoSobre(d), escuro ? 0xFFEDEDF0 : 0xFF17171C);
  }

  /// Modo escuro? null = seguir o celular.
  bool? get escuro => switch (fundo) {
        'claro' => false,
        'escuro' || 'preto' => true,
        'sistema' => null,
        _ => base.escuro,
      };

  Map<String, Object?> toJson() => {
        'preset': preset,
        if (destaque != null) 'destaque': destaque,
        'fundo': fundo,
        'cantosRetos': cantosRetos,
        'escalaTexto': escalaTexto,
        'grade': grade,
      };

  static Aparencia fromJson(Map j) => Aparencia(
        preset: presets.any((p) => p.id == j['preset']) ? j['preset'] as String : 'escuro_rosa',
        destaque: j['destaque'] as int?,
        fundo: fundos.containsKey(j['fundo']) ? j['fundo'] as String : 'tema',
        cantosRetos: j['cantosRetos'] == true,
        escalaTexto: ((j['escalaTexto'] as num?) ?? 1.0).toDouble().clamp(0.9, 1.3),
        grade: j['grade'] != false,
      );

  Aparencia copia() => Aparencia.fromJson(toJson());
}

/// Lê e grava aparencia.json (arquivo ilegível = padrão).
class ArquivoAparencia {
  final File arquivo;
  ArquivoAparencia(this.arquivo);

  Aparencia ler() {
    try {
      return Aparencia.fromJson(jsonDecode(arquivo.readAsStringSync()) as Map);
    } catch (_) {
      return Aparencia();
    }
  }

  void gravar(Aparencia a) {
    final tmp = File('${arquivo.path}.tmp')..writeAsStringSync(jsonEncode(a.toJson()), flush: true);
    tmp.renameSync(arquivo.path);
  }
}
