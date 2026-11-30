// Máscaras binárias em Uint8List (0/1) e as operações do motor.
// Tudo O(N), em Dart compilado (AOT): roda dentro do isolate de trabalho.
import 'dart:typed_data';

class Mascara {
  final int w, h;
  final Uint8List d;

  Mascara(this.w, this.h) : d = Uint8List(w * h);
  Mascara.de(this.w, this.h, this.d);

  bool at(int x, int y) => d[y * w + x] != 0;
  void set(int x, int y, [bool v = true]) => d[y * w + x] = v ? 1 : 0;

  Mascara copia() => Mascara.de(w, h, Uint8List.fromList(d));

  bool get algum {
    for (var i = 0; i < d.length; i++) {
      if (d[i] != 0) return true;
    }
    return false;
  }

  int get soma {
    var s = 0;
    for (var i = 0; i < d.length; i++) {
      s += d[i];
    }
    return s;
  }

  Mascara e(Mascara o) {
    final r = Mascara(w, h);
    for (var i = 0; i < d.length; i++) {
      r.d[i] = d[i] & o.d[i];
    }
    return r;
  }

  Mascara ou(Mascara o) {
    final r = Mascara(w, h);
    for (var i = 0; i < d.length; i++) {
      r.d[i] = d[i] | o.d[i];
    }
    return r;
  }

  /// this & ~o
  Mascara menos(Mascara o) {
    final r = Mascara(w, h);
    for (var i = 0; i < d.length; i++) {
      r.d[i] = d[i] & (1 - o.d[i]);
    }
    return r;
  }

  Mascara nao() {
    final r = Mascara(w, h);
    for (var i = 0; i < d.length; i++) {
      r.d[i] = 1 - d[i];
    }
    return r;
  }

  void ouIgual(Mascara o) {
    for (var i = 0; i < d.length; i++) {
      d[i] |= o.d[i];
    }
  }

  void eIgual(Mascara o) {
    for (var i = 0; i < d.length; i++) {
      d[i] &= o.d[i];
    }
  }

  /// Recorte (cópia) [x0,x1) x [y0,y1).
  Mascara recorte(int x0, int y0, int x1, int y1) {
    final r = Mascara(x1 - x0, y1 - y0);
    for (var y = y0; y < y1; y++) {
      r.d.setRange((y - y0) * r.w, (y - y0 + 1) * r.w, d, y * w + x0);
    }
    return r;
  }

  /// Caixa justa (x0, y0, x1, y1) ou null se vazia.
  (int, int, int, int)? caixa() {
    var x0 = w, y0 = h, x1 = -1, y1 = -1;
    for (var y = 0; y < h; y++) {
      final b = y * w;
      for (var x = 0; x < w; x++) {
        if (d[b + x] != 0) {
          if (x < x0) x0 = x;
          if (x > x1) x1 = x;
          if (y < y0) y0 = y;
          y1 = y;
        }
      }
    }
    return x1 < 0 ? null : (x0, y0, x1 + 1, y1 + 1);
  }

  bool get tocaBorda {
    for (var x = 0; x < w; x++) {
      if (d[x] != 0 || d[(h - 1) * w + x] != 0) return true;
    }
    for (var y = 0; y < h; y++) {
      if (d[y * w] != 0 || d[y * w + w - 1] != 0) return true;
    }
    return false;
  }
}

/// Componente(s) 4-conectado(s) de [ok] que contêm as sementes (balde de tinta).
/// Varredura por trechos de linha: O(N), sem limite de iterações.
Mascara propagar(Mascara ok, Mascara sementes) {
  final w = ok.w, h = ok.h, o = ok.d;
  final reg = Mascara(w, h);
  final r = reg.d;
  final pilha = <int>[];
  for (var i = 0; i < o.length; i++) {
    if (sementes.d[i] != 0 && o[i] != 0 && r[i] == 0) {
      pilha.add(i);
      _encher(o, r, w, h, pilha);
    }
  }
  return reg;
}

/// Mesmo que [propagar] a partir de índices de pixel.
Mascara propagarDe(Mascara ok, List<int> sementes) {
  final reg = Mascara(ok.w, ok.h);
  final pilha = <int>[];
  for (final i in sementes) {
    if (i >= 0 && i < ok.d.length && ok.d[i] != 0 && reg.d[i] == 0) {
      pilha.add(i);
      _encher(ok.d, reg.d, ok.w, ok.h, pilha);
    }
  }
  return reg;
}

void _encher(Uint8List o, Uint8List r, int w, int h, List<int> pilha) {
  while (pilha.isNotEmpty) {
    final i = pilha.removeLast();
    if (r[i] != 0) continue;
    final y = i ~/ w;
    final base = y * w;
    var a = i - base, b = a;
    while (a > 0 && o[base + a - 1] != 0 && r[base + a - 1] == 0) {
      a--;
    }
    while (b < w - 1 && o[base + b + 1] != 0 && r[base + b + 1] == 0) {
      b++;
    }
    for (var x = a; x <= b; x++) {
      r[base + x] = 1;
    }
    for (var k = 0; k < 2; k++) {
      final yy = k == 0 ? y - 1 : y + 1;
      if (yy < 0 || yy >= h) continue;
      final bb = yy * w;
      var dentro = false;
      for (var x = a; x <= b; x++) {
        final j = bb + x;
        final pode = o[j] != 0 && r[j] == 0;
        if (pode && !dentro) {
          pilha.add(j);
          dentro = true;
        } else if (!pode) {
          dentro = false;
        }
      }
    }
  }
}

/// Região + tudo que ela cerca (buracos preenchidos).
Mascara preencherBuracos(Mascara reg) {
  final w = reg.w, h = reg.h;
  final fora = reg.nao();
  final sem = <int>[];
  for (var x = 0; x < w; x++) {
    sem.add(x);
    sem.add((h - 1) * w + x);
  }
  for (var y = 0; y < h; y++) {
    sem.add(y * w);
    sem.add(y * w + w - 1);
  }
  final alcancado = propagarDe(fora, sem);
  return alcancado.nao();
}

/// Dilatação em cruz repetida r vezes = distância de Manhattan <= r.
/// Transformada de distância L1 em duas passadas: O(N) qualquer que seja r.
Mascara dilatar(Mascara m, int r) {
  if (r <= 0) return m.copia();
  final w = m.w, h = m.h;
  final inf = r + 1;
  final dist = Uint16List(w * h);
  for (var i = 0; i < dist.length; i++) {
    dist[i] = m.d[i] != 0 ? 0 : inf;
  }
  for (var y = 0; y < h; y++) {
    final b = y * w;
    for (var x = 0; x < w; x++) {
      var v = dist[b + x];
      if (v == 0) continue;
      if (x > 0 && dist[b + x - 1] + 1 < v) v = dist[b + x - 1] + 1;
      if (y > 0 && dist[b - w + x] + 1 < v) v = dist[b - w + x] + 1;
      dist[b + x] = v > inf ? inf : v;
    }
  }
  final out = Mascara(w, h);
  for (var y = h - 1; y >= 0; y--) {
    final b = y * w;
    for (var x = w - 1; x >= 0; x--) {
      var v = dist[b + x];
      if (v != 0) {
        if (x < w - 1 && dist[b + x + 1] + 1 < v) v = dist[b + x + 1] + 1;
        if (y < h - 1 && dist[b + w + x] + 1 < v) v = dist[b + w + x] + 1;
        dist[b + x] = v;
      }
      if (v <= r) out.d[b + x] = 1;
    }
  }
  return out;
}

/// Componentes 4-conectados: (n, rótulos 1..n-1; 0 = fundo).
/// Rótulos numerados pela ordem do 1º pixel (varredura por linhas).
(int, Int32List) rotular(Mascara m) {
  final w = m.w, h = m.h;
  final rot = Int32List(w * h);
  final pai = <int>[0];
  int raiz(int a) {
    while (pai[a] != a) {
      pai[a] = pai[pai[a]];
      a = pai[a];
    }
    return a;
  }

  for (var y = 0; y < h; y++) {
    final b = y * w;
    for (var x = 0; x < w; x++) {
      if (m.d[b + x] == 0) continue;
      final esq = x > 0 ? rot[b + x - 1] : 0;
      final cima = y > 0 ? rot[b - w + x] : 0;
      if (esq == 0 && cima == 0) {
        pai.add(pai.length);
        rot[b + x] = pai.length - 1;
      } else if (esq != 0 && cima != 0) {
        final ra = raiz(esq), rb = raiz(cima);
        if (ra != rb) {
          if (ra < rb) {
            pai[rb] = ra;
          } else {
            pai[ra] = rb;
          }
        }
        rot[b + x] = esq;
      } else {
        rot[b + x] = esq != 0 ? esq : cima;
      }
    }
  }
  // renumera em ordem de aparição
  final novo = Int32List(pai.length);
  var n = 1;
  for (var i = 0; i < rot.length; i++) {
    final v = rot[i];
    if (v == 0) continue;
    final rr = raiz(v);
    if (novo[rr] == 0) novo[rr] = n++;
    rot[i] = novo[rr];
  }
  return (n, rot);
}

/// Tapa pixels isolados que quebrariam uma linha de texto.
Mascara fecharFurinhos(Mascara a) {
  final w = a.w, h = a.h;
  final r = a.copia();
  for (var y = 1; y < h - 1; y++) {
    for (var x = 0; x < w; x++) {
      if (a.d[(y - 1) * w + x] != 0 && a.d[(y + 1) * w + x] != 0) r.d[y * w + x] = 1;
    }
  }
  for (var y = 0; y < h; y++) {
    final b = y * w;
    for (var x = 1; x < w - 1; x++) {
      if (a.d[b + x - 1] != 0 && a.d[b + x + 1] != 0) r.d[b + x] = 1;
    }
  }
  return r;
}
