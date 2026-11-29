// Estruturas do motor (porta de Linha/Regiao/Grupo/Plano do tradutor_manga.py v3.6).
import 'dart:math' as math;

import 'mascara.dart';

final _letra = RegExp(r'\p{L}', unicode: true);
final _descendente = RegExp(r'[gjpqy]');

bool eLetra(String c) => _letra.hasMatch(c);
bool eMaiuscula(String c) => c != c.toLowerCase() && c == c.toUpperCase();

/// Uma linha de texto lida pelo OCR, em coordenadas da página.
class Linha {
  int x1, y1, x2, y2;
  String texto;
  double conf;

  Linha(num ax1, num ay1, num ax2, num ay2, this.texto, [this.conf = 1.0])
      : x1 = math.min(ax1, ax2).round(),
        x2 = math.max(ax1, ax2).round(),
        y1 = math.min(ay1, ay2).round(),
        y2 = math.max(ay1, ay2).round();

  int get w => x2 - x1;
  int get h => y2 - y1;

  bool get vertical => h > 1.8 * w && texto.runes.length > 1;

  /// Tamanho aproximado das letras originais.
  int get altura => math.max(4, vertical ? w : h);

  (double, double) get centro => ((x1 + x2) / 2, (y1 + y2) / 2);

  /// Altura de MAIÚSCULA que o texto traduzido deve ter (px).
  double get corpo {
    final letras = texto.split('').where(eLetra).toList();
    final latino = letras.isNotEmpty && letras.every((c) => c.codeUnitAt(0) < 0x2E80);
    final alt = alturaEstimada(latino);
    if (vertical || !latino) return alt * 0.70;
    if (letras.every(eMaiuscula) || !_descendente.hasMatch(texto)) return alt * 0.97;
    return alt * 0.79;
  }

  /// Altura de UMA linha de letras (o OCR às vezes junta 2-3 linhas numa caixa).
  double alturaEstimada(bool latino) {
    var alt = altura.toDouble();
    final n = texto.runes.where((r) => String.fromCharCode(r).trim().isNotEmpty).length;
    final comp = vertical ? h : w;
    double esperado, limite;
    if (latino && !vertical) {
      if (n < 4) return alt;
      esperado = comp / (0.62 * n);
      limite = 2.0;
    } else {
      if (n < 3) return alt;
      esperado = comp / n;
      limite = 1.7;
    }
    if (esperado > 0 && alt > limite * esperado) {
      final linhas = math.max(1, (alt / (esperado * 1.15)).round());
      alt = math.max(4.0, alt / linhas);
    }
    return alt;
  }

  Map<String, Object> toJson() => {'b': [x1, y1, x2, y2], 't': texto, 'c': conf};
  static Linha fromJson(Map j) {
    final b = (j['b'] as List).cast<num>();
    return Linha(b[0], b[1], b[2], b[3], j['t'] as String, (j['c'] as num).toDouble());
  }

  @override
  String toString() => 'Linha($x1,$y1,$x2,$y2,"$texto")';
}

/// Área onde o texto pode ficar, como máscara numa janela da página.
class Regiao {
  int x0, y0;
  Mascara area;
  Mascara? fundo;
  bool fechada;
  Regiao(this.x0, this.y0, this.area, this.fundo, [this.fechada = false]);
}

class Plano {
  int tam;
  List<String> linhas;
  List<(double, double)> centros;
  bool transbordou;
  List<double>? balaoExtra;
  Plano(this.tam, this.linhas, this.centros, [this.transbordou = false, this.balaoExtra]);
}

double mediana(List<double> v) {
  if (v.isEmpty) return 0;
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

class Grupo {
  List<Linha> linhas;
  String tipo; // balao | liso | arte
  List<int> cor; // RGB do fundo
  Regiao? regiao;
  String original = '';
  String traducao = '';
  int tamanhoMax = 0;
  Plano? plano;
  Mascara? tinta;
  List<int>? corTexto;

  Grupo(this.linhas, [this.tipo = 'arte', this.cor = const [255, 255, 255], this.regiao]);

  (int, int, int, int) get caixa => (
        linhas.map((l) => l.x1).reduce(math.min),
        linhas.map((l) => l.y1).reduce(math.min),
        linhas.map((l) => l.x2).reduce(math.max),
        linhas.map((l) => l.y2).reduce(math.max),
      );

  int get alturaLetra => mediana(linhas.map((l) => l.altura.toDouble()).toList()).toInt();
  double get corpo => mediana(linhas.map((l) => l.corpo).toList());
  bool get vertical => linhas.where((l) => l.vertical).length > linhas.length / 2;
}
