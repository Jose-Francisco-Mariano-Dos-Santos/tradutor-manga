// Tamanho da letra e escala da imagem que vai ao OCR.
//
// O ML Kit precisa de letra com ≥ 16 px (latino) e ≥ 24 px (coreano, japonês,
// chinês); acima de 24 px não melhora. Página grande é reduzida (mais rápido),
// mas nunca a ponto de a letra ficar abaixo disso; página de letra miúda é
// ampliada (até 2x). A altura da letra vem da própria leitura do OCR: as caixas
// das linhas existem mesmo quando o texto sai errado.
import 'dart:math' as math;

import 'modelos.dart';
import 'texto.dart';

/// Altura da caixa da linha (px, na imagem enviada ao OCR) que ele lê bem.
/// A caixa latina inclui ascendentes/descendentes: um pouco mais que 16.
double alvoLetra(String idioma) => idiomas[idioma]?.letras.isEmpty ?? true ? 20 : 24;

/// Altura típica da letra na página original (px), ou null se a leitura tem
/// linhas de menos para dizer (página sem texto).
double? letraDaLeitura(List<Linha> linhas) {
  final alts = [
    for (final l in linhas)
      // 1 caractere solto costuma ser ruído (ponto, traço da arte)
      if (l.texto.replaceAll(RegExp(r'\s'), '').runes.length >= 2 && l.altura < 400) l.altura.toDouble()
  ];
  if (alts.length < 2) return null;
  return mediana(alts);
}

/// Escala da página original para a imagem do OCR. [letra] = altura típica
/// da letra (px na original), se já conhecida.
double escalaOcr(int largura, double? letra, double alvo,
    {int larguraMax = 1600, double ampliarMax = 2.0, int larguraTeto = 2400}) {
  final base = math.min(1.0, larguraMax / largura);
  if (letra == null || letra <= 0) return base;
  final precisa = alvo / letra;
  if (precisa <= base * 1.15) return base; // ganho pequeno: não paga o custo
  final teto = math.min(ampliarMax, math.max(base, larguraTeto / largura));
  return math.min(precisa, teto);
}

/// Quanto texto plausível uma leitura tem (para comparar duas leituras).
double pontosLeitura(List<Linha> linhas, String idioma) {
  var p = 0.0;
  for (final l in linhas) {
    if (!textoPlausivel(l.texto, idioma)) continue;
    p += l.texto.replaceAll(RegExp(r'\s'), '').runes.length * l.conf.clamp(0.05, 1.0);
  }
  return p;
}
