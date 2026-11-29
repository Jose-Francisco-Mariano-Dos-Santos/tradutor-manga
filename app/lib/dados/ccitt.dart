// Decodificador CCITT (fax) para PDFs escaneados em preto e branco:
// Grupo 4 (K < 0) e Grupo 3 unidimensional (K = 0). Saída: linhas de 1 bit
// (MSB primeiro) com o preto = 0, como o cinza de 1 bit do PNG/PDF.
import 'dart:typed_data';

// Códigos de comprimento de corrida (ITU-T T.4): corrida -> código em bits.
const _brancoTerm = [
  '00110101', '000111', '0111', '1000', '1011', '1100', '1110', '1111', '10011', '10100', '00111', '01000', //
  '001000', '000011', '110100', '110101', '101010', '101011', '0100111', '0001100', '0001000', '0010111',
  '0000011', '0000100', '0101000', '0101011', '0010011', '0100100', '0011000', '00000010', '00000011',
  '00011010', '00011011', '00010010', '00010011', '00010100', '00010101', '00010110', '00010111', '00101000',
  '00101001', '00101010', '00101011', '00101100', '00101101', '00000100', '00000101', '00001010', '00001011',
  '01010010', '01010011', '01010100', '01010101', '00100100', '00100101', '01011000', '01011001', '01011010',
  '01011011', '01001010', '01001011', '00110010', '00110011', '00110100',
];
const _brancoMakeup = [
  '11011', '10010', '010111', '0110111', '00110110', '00110111', '01100100', '01100101', '01101000', //
  '01100111', '011001100', '011001101', '011010010', '011010011', '011010100', '011010101', '011010110',
  '011010111', '011011000', '011011001', '011011010', '011011011', '010011000', '010011001', '010011010',
  '011000', '010011011',
];
const _pretoTerm = [
  '0000110111', '010', '11', '10', '011', '0011', '0010', '00011', '000101', '000100', '0000100', '0000101', //
  '0000111', '00000100', '00000111', '000011000', '0000010111', '0000011000', '0000001000', '00001100111',
  '00001101000', '00001101100', '00000110111', '00000101000', '00000010111', '00000011000', '000011001010',
  '000011001011', '000011001100', '000011001101', '000001101000', '000001101001', '000001101010',
  '000001101011', '000011010010', '000011010011', '000011010100', '000011010101', '000011010110',
  '000011010111', '000001101100', '000001101101', '000011011010', '000011011011', '000001010100',
  '000001010101', '000001010110', '000001010111', '000001100100', '000001100101', '000001010010',
  '000001010011', '000000100100', '000000110111', '000000111000', '000000100111', '000000101000',
  '000001011000', '000001011001', '000000101011', '000000101100', '000001011010', '000001100110',
  '000001100111',
];
const _pretoMakeup = [
  '0000001111', '000011001000', '000011001001', '000001011011', '000000110011', '000000110100', //
  '000000110101', '0000001101100', '0000001101101', '0000001001010', '0000001001011', '0000001001100',
  '0000001001101', '0000001110010', '0000001110011', '0000001110100', '0000001110101', '0000001110110',
  '0000001110111', '0000001010010', '0000001010011', '0000001010100', '0000001010101', '0000001011010',
  '0000001011011', '0000001100100', '0000001100101',
];
const _makeupComum = [
  '00000001000', '00000001100', '00000001101', '000000010010', '000000010011', '000000010100', //
  '000000010101', '000000010110', '000000010111', '000000011100', '000000011101', '000000011110',
  '000000011111',
];

/// (comprimento << 16 | valor) -> corrida.
Map<int, int> _tabela(List<String> term, List<String> makeup) {
  final t = <int, int>{};
  void por(String c, int corrida) => t[c.length << 16 | int.parse(c, radix: 2)] = corrida;
  for (var i = 0; i < term.length; i++) {
    por(term[i], i);
  }
  for (var i = 0; i < makeup.length; i++) {
    por(makeup[i], 64 * (i + 1));
  }
  for (var i = 0; i < _makeupComum.length; i++) {
    por(_makeupComum[i], 1792 + 64 * i);
  }
  return t;
}

final _branco = _tabela(_brancoTerm, _brancoMakeup);
final _preto = _tabela(_pretoTerm, _pretoMakeup);

class _Bits {
  final Uint8List d;
  int pos = 0; // em bits
  _Bits(this.d);
  bool get fim => pos >= d.length * 8;
  int bit() {
    if (fim) throw const FormatException('fim dos dados CCITT');
    final v = (d[pos >> 3] >> (7 - (pos & 7))) & 1;
    pos++;
    return v;
  }

  /// Olha [n] bits sem consumir (zeros além do fim).
  int espiar(int n) {
    var v = 0;
    for (var k = 0; k < n; k++) {
      final p = pos + k;
      v = v << 1 | (p < d.length * 8 ? (d[p >> 3] >> (7 - (p & 7))) & 1 : 0);
    }
    return v;
  }

  void alinhar() => pos = (pos + 7) & ~7;
}

int _corrida(_Bits b, bool preto) {
  final t = preto ? _preto : _branco;
  var total = 0;
  while (true) {
    var v = 0;
    int? r;
    for (var n = 1; n <= 13; n++) {
      v = v << 1 | b.bit();
      r = t[n << 16 | v];
      if (r != null) break;
    }
    if (r == null) throw const FormatException('código CCITT inválido');
    total += r;
    if (r < 64) return total;
  }
}

/// Decodifica [dados] em [linhas] x [colunas]. [k] < 0 = Grupo 4; 0 = Grupo 3
/// 1D. [pretoE1]: /BlackIs1 do PDF. null = parâmetros que não sei ler.
Uint8List? decodificarCcitt(Uint8List dados,
    {required int colunas, required int linhas, int k = 0, bool pretoE1 = false, bool alinhado = false}) {
  if (k > 0 || colunas <= 0) return null;
  final porLinha = (colunas + 7) >> 3;
  final out = Uint8List(porLinha * linhas);
  final b = _Bits(dados);
  var ref = <int>[]; // mudanças de cor da linha de cima (começa branca)
  for (var y = 0; y < linhas; y++) {
    if (alinhado) b.alinhar();
    // EOL (000000000001) opcional entre linhas
    while (b.espiar(12) == 1) {
      b.pos += 12;
    }
    if (b.fim) break;
    final atual = <int>[];
    void mudar(int p) {
      if (atual.isNotEmpty && atual.last == p) {
        atual.removeLast(); // duas mudanças no mesmo lugar se anulam
      } else {
        atual.add(p);
      }
    }

    try {
      if (k == 0) {
        var a = 0;
        var preto = false;
        while (a < colunas) {
          a += _corrida(b, preto);
          mudar(a < colunas ? a : colunas);
          preto = !preto;
        }
      } else {
        var a0 = -1;
        var preto = false;
        while (a0 < colunas) {
          // b1: 1ª mudança da linha de cima depois de a0 que vai para a cor oposta
          var i = 0;
          while (i < ref.length && (ref[i] <= a0 || (i.isEven) == preto)) {
            i++;
          }
          final b1 = i < ref.length ? ref[i] : colunas;
          final b2 = i + 1 < ref.length ? ref[i + 1] : colunas;
          if (b.bit() == 1) {
            // V0
            mudar(b1);
            a0 = b1;
            preto = !preto;
          } else if (b.bit() == 1) {
            if (b.bit() == 1) {
              mudar(b1 + 1); // VR1 (011)
              a0 = b1 + 1;
            } else {
              mudar(b1 - 1); // VL1 (010)
              a0 = b1 - 1;
            }
            preto = !preto;
          } else if (b.bit() == 1) {
            // horizontal (001)
            final ini = a0 < 0 ? 0 : a0;
            final a1 = ini + _corrida(b, preto);
            final a2 = a1 + _corrida(b, !preto);
            mudar(a1);
            mudar(a2);
            a0 = a2;
          } else if (b.bit() == 1) {
            a0 = b2; // passagem (0001)
          } else {
            // 00001x / 000001x: verticais de 2 e 3; 0000001 = extensão (não suportada)
            int d;
            if (b.bit() == 1) {
              d = b.bit() == 1 ? 2 : -2;
            } else if (b.bit() == 1) {
              d = b.bit() == 1 ? 3 : -3;
            } else {
              break; // EOFB / extensão: acabou
            }
            mudar(b1 + d);
            a0 = b1 + d;
            preto = !preto;
          }
        }
      }
    } on FormatException {
      break; // dados truncados: o que veio até aqui fica
    }
    // pinta a linha (começa branca; preto = 0 no PNG)
    final base = y * porLinha;
    out.fillRange(base, base + porLinha, 0xFF);
    for (var j = 0; j + 1 <= atual.length; j += 2) {
      final x0 = atual[j].clamp(0, colunas), x1 = (j + 1 < atual.length ? atual[j + 1] : colunas).clamp(0, colunas);
      for (var x = x0; x < x1; x++) {
        out[base + (x >> 3)] &= ~(0x80 >> (x & 7));
      }
    }
    ref = atual.where((p) => p < colunas).toList();
  }
  if (pretoE1) {
    for (var i = 0; i < out.length; i++) {
      out[i] = ~out[i] & 0xFF;
    }
  }
  return out;
}
