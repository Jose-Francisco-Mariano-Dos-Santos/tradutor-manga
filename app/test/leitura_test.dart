// Leitura de imagem ruim (fase 9): escala do OCR pela altura da letra,
// releitura ampliada na esteira.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/letra.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/nucleo/repescagem.dart';
import 'package:tradutor_manga/servicos/processador.dart';
import 'package:tradutor_manga/servicos/trabalhador.dart';

import 'fakes.dart';

Linha _l(int alt, String t, [double conf = 0.9]) => Linha(10, 10, 300, 10 + alt, t, conf);

void main() {
  group('escala do OCR pela letra', () {
    test('sem letra conhecida: só reduz página larga (como antes)', () {
      expect(escalaOcr(800, null, 24), 1.0);
      expect(escalaOcr(3200, null, 24), 0.5);
    });
    test('letra boa não amplia (webtoon de 720 px com letra de 28 px)', () {
      expect(escalaOcr(720, 28, 24), 1.0);
    });
    test('letra miúda amplia até o alvo, no máximo 2x', () {
      expect(escalaOcr(800, 16, 24), closeTo(1.5, 1e-9));
      expect(escalaOcr(800, 8, 24), 2.0);
    });
    test('página larga com letra pequena: reduz menos, sem passar do teto de largura', () {
      expect(escalaOcr(3000, 30, 24), closeTo(0.8, 1e-9)); // em vez de 0,53
      expect(escalaOcr(3000, 10, 24), closeTo(0.8, 1e-9)); // teto de 2400 px
    });
    test('ganho pequeno (< 15%) não paga o custo', () {
      expect(escalaOcr(800, 22, 24), 1.0);
    });
    test('alvo do ML Kit: 24 px em CJK, 20 px na caixa latina', () {
      expect(alvoLetra('ko'), 24);
      expect(alvoLetra('ja'), 24);
      expect(alvoLetra('en'), 20);
    });
  });

  test('altura da letra = mediana das linhas; caractere solto não conta', () {
    expect(letraDaLeitura([_l(12, '안녕'), _l(14, '하세요'), _l(13, '뭐야'), _l(3, '.')]), 13);
    expect(letraDaLeitura([_l(12, '안녕')]), isNull);
  });

  test('pontos: lixo vale 0, texto plausível vale pelas letras e confiança', () {
    expect(pontosLeitura([_l(12, '..::'), _l(12, '|||')], 'ko'), 0);
    expect(pontosLeitura([_l(12, '안녕하세요', 1)], 'ko'), 5);
    expect(pontosLeitura([_l(12, '안녕하세요', 0.5)], 'ko'), 2.5);
  });

  group('esteira', () {
    // OCR falso: com letra de 12 px, só lê ampliado (escala ≥ 1,5); sem ampliar sai lixo
    List<Linha> ler(double escala) => escala >= 1.5
        ? [Linha(10, 10, 300, 22, '안녕하세요', 0.9), Linha(10, 30, 300, 42, '괜찮아요', 0.9)]
        : [Linha(10, 10, 300, 22, '..::', 0.3), Linha(10, 30, 300, 42, '|:|', 0.3)];

    Future<(Processador, AmbienteFalso, Capitulo)> preparar(int paginas) async {
      final amb = AmbienteFalso(nTrilhas: 1)..ocr.porEscala = ler;
      final p = Processador(amb);
      await p.iniciar();
      final cap = await p.bib.importar(
        'Cap',
        [for (var i = 1; i <= paginas; i++) Entrada('$i.png', () async => png(800, 1200))],
        const Config(origem: 'ko', destino: 'pt'),
      );
      return (p, amb, cap!);
    }

    test('REGRESSÃO (9a): letra miúda -> relê ampliado e fica com a leitura boa', () async {
      final (p, amb, cap) = await preparar(1);
      p.enfileirar(cap);
      await p.ocioso();
      expect(amb.trilhas.single.refaixas, [2.0]);
      expect(cap.ocrSalvo(cap.chaves.single)!.map((l) => l.texto), ['안녕하세요', '괜찮아요']);
      expect(cap.paginas.values.single, 'ok');
      amb.apagar();
    });

    test('as páginas seguintes já abrem ampliadas (sem ler duas vezes)', () async {
      final (p, amb, cap) = await preparar(5);
      p.enfileirar(cap);
      await p.ocioso();
      final t = amb.trilhas.single;
      // só as que abriram antes da 1ª leitura terminar (2 por trilha) leem duas vezes
      expect(t.refaixas.length, lessThanOrEqualTo(Processador.paginasPorTrilha));
      expect(t.letras.last, 12);
      expect(amb.ocr.leituras, 5 + t.refaixas.length);
      for (final k in cap.chaves) {
        expect(cap.ocrSalvo(k)!.first.texto, '안녕하세요');
      }
      amb.apagar();
    });

    test('leitura boa de primeira: não relê', () async {
      final (p, amb, cap) = await preparar(2);
      amb.ocr.porEscala = null; // linha padrão de 30 px
      p.enfileirar(cap);
      await p.ocioso();
      expect(amb.trilhas.single.refaixas, isEmpty);
      expect(amb.ocr.leituras, 2);
      amb.apagar();
    });
  });

  group('repescagem (9b)', () {
    Img pagina(int w, int h, List<int> fundo) {
      final img = Img.vazia(w, h);
      for (var i = 0; i < w * h; i++) {
        img.px.setRange(i * 3, i * 3 + 3, fundo);
      }
      return img;
    }

    void retangulo(Img img, int x0, int y0, int x1, int y1, List<int> cor) {
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          img.px.setRange((y * img.w + x) * 3, (y * img.w + x) * 3 + 3, cor);
        }
      }
    }

    // "letra" = contorno 12x16 com traço de 2 px (parece sílaba, não mancha)
    void letras(Img img, int x0, int y0, int n, List<int> cor) {
      for (var i = 0; i < n; i++) {
        final x = x0 + i * 18;
        retangulo(img, x, y0, x + 12, y0 + 2, cor);
        retangulo(img, x, y0 + 14, x + 12, y0 + 16, cor);
        retangulo(img, x, y0, x + 2, y0 + 16, cor);
        retangulo(img, x + 10, y0, x + 12, y0 + 16, cor);
        retangulo(img, x + 5, y0 + 4, x + 7, y0 + 12, cor);
      }
    }

    const branco = [255, 255, 255], preto = [0, 0, 0];

    test('acha a fala que a 1ª leitura não cobriu; a coberta não relê', () {
      final img = pagina(600, 400, branco);
      letras(img, 100, 100, 6, preto); // lida
      letras(img, 100, 260, 6, preto); // perdida
      final lida = Linha(98, 98, 210, 118, '안녕하세요');
      final r = regioesSuspeitas(img, [lida], const []);
      expect(r, hasLength(1));
      final (x1, y1, x2, y2) = r.single;
      expect(x1 <= 100 && x2 >= 202 && y1 <= 260 && y2 >= 276, isTrue, reason: '$r');
      expect(y1 > 200, isTrue, reason: 'não pega a fala já lida');
    });

    test('leitura ruim (lixo) sempre volta para reler', () {
      final img = pagina(600, 400, branco);
      final r = regioesSuspeitas(img, const [], [Linha(50, 50, 150, 70, '..::', 0.2)]);
      expect(r, hasLength(1));
    });

    test('desenho não é texto: rosto (2 olhos + boca) e mancha grande ficam de fora', () {
      final img = pagina(400, 300, branco);
      retangulo(img, 100, 100, 110, 110, preto); // olho
      retangulo(img, 140, 100, 150, 110, preto); // olho
      retangulo(img, 110, 130, 140, 136, preto); // boca
      retangulo(img, 250, 50, 330, 200, preto); // mancha
      expect(pareceTexto(img, 90, 90, 160, 145), isNull);
      expect(regioesSuspeitas(img, const [], const []), isEmpty);
    });

    test('realce: texto colorido em fundo colorido vira preto no branco; recorte pequeno amplia 3x', () {
      final img = pagina(300, 100, [250, 220, 60]); // amarelo
      letras(img, 20, 30, 5, [200, 30, 30]); // vermelho
      final (cinza, f) = realcarRecorte(img, (10, 20, 120, 56));
      expect(f, 3.0);
      const w = 110;
      expect(cinza[0], greaterThan(240), reason: 'fundo vira branco');
      expect(cinza[(30 - 20) * w + (20 - 10)], lessThan(15), reason: 'traço vira preto');
    });

    test('leitura suspeita: poucas letras para a caixa, ou escrita misturada', () {
      expect(leituraSuspeita(Linha(0, 0, 200, 20, '안'), 'ko'), isTrue);
      expect(leituraSuspeita(Linha(0, 0, 100, 20, '안녕하세요'), 'ko'), isFalse);
      expect(leituraSuspeita(Linha(0, 0, 100, 20, 'abc안녕'), 'ko'), isTrue);
      expect(leituraSuspeita(Linha(0, 0, 100, 20, 'Hello there'), 'en'), isFalse);
    });

    test('juntar: só troca o trecho se a releitura for melhor', () {
      final velha = Linha(10, 10, 100, 30, '..', 0.2);
      final fora = Linha(300, 300, 400, 320, '그래', 0.9);
      final boa = Linha(12, 12, 98, 28, '안녕하세요', 0.9);
      final r = juntarReleitura([velha, fora], [(0, 0, 120, 40)], [
        [boa]
      ], 'ko');
      expect(r.map((l) => l.texto), unorderedEquals(['그래', '안녕하세요']));
      // releitura pior (lixo) não apaga o que havia
      final mantida = [Linha(10, 10, 100, 30, '안녕하세요', 0.9)];
      expect(
          identical(
              juntarReleitura(mantida, [(0, 0, 120, 40)], [
                [Linha(12, 12, 98, 28, '|:|', 0.9)]
              ], 'ko'),
              mantida),
          isTrue);
    });

    test('mosaico -> coordenadas da página (canto, topo e ampliação de cada trecho)', () {
      final rep = Repescagem([FaixaOcr(0, 1, 500, 600, Uint8List(4))], [
        Trecho((100, 200, 160, 240), 0, 40, 0, 2.0), // 120x80 no mosaico, topo 0
        Trecho((300, 50, 400, 90), 0, 40, 120, 3.0), // 300x120, topo 120
      ]);
      final r = rep.devolver([
        [Linha(40, 0, 160, 40, 'a'), Linha(40, 150, 340, 210, 'b')]
      ]);
      expect([r[0].single.x1, r[0].single.y1, r[0].single.x2, r[0].single.y2], [100, 200, 160, 220]);
      expect([r[1].single.x1, r[1].single.y1, r[1].single.x2, r[1].single.y2], [300, 60, 400, 80]);
    });

    test('mosaico: empilha com vão, quebra ao passar da altura, e volta para a página', () {
      Pedaco pd(int w, int h, int cor) => Pedaco((0, 0, w, h), Uint8List(w * h)..fillRange(0, w * h, cor), w, h, 1);
      final (ms, ts) = montarMosaicos([pd(100, 50, 0), pd(60, 30, 7), pd(80, 300, 9)], altura: 200, vao: 10);
      expect(ms.map((m) => (m.$2, m.$3)), [(120, 90), (100, 300)]);
      expect(ts.map((t) => (t.mosaico, t.esquerda, t.topo)), [(0, 10, 0), (0, 10, 60), (1, 10, 0)]);
      final (rgba, w, _) = ms.first;
      int px(int x, int y) => rgba[(y * w + x) * 4];
      expect(px(5, 5), 255, reason: 'margem branca');
      expect(px(10, 0), 0);
      expect(px(10, 55), 255, reason: 'vão entre trechos');
      expect(px(10, 60), 7);
    });

    test('REGRESSÃO (9b): a fala perdida na 1ª leitura aparece depois da repescagem', () async {
      final amb = AmbienteFalso(nTrilhas: 1);
      final p = Processador(amb);
      await p.iniciar();
      final perdida = Linha(10, 500, 300, 540, '괜찮아요', 0.9);
      amb.ocr.linhas = [Linha(10, 10, 300, 50, '안녕하세요', 0.9)];
      amb.ocr.porFaixa = (f) => f.w == 777 ? [Linha(40, 0, 620, 80, perdida.texto, 0.9)] : null;
      amb.trilhas.single.aoRepescar = (boas, ruins) =>
          Repescagem([FaixaOcr(0, 1, 777, 120, Uint8List(4))], [Trecho((10, 500, 300, 540), 0, 40, 0, 2.0)]);
      final cap = (await p.bib.importar('Cap', [Entrada('1.png', () async => png(800, 1200))],
          const Config(origem: 'ko', destino: 'pt')))!;
      p.enfileirar(cap);
      await p.ocioso();
      expect(cap.ocrSalvo(cap.chaves.single)!.map((l) => l.texto), containsAll(['안녕하세요', '괜찮아요']));
      expect(amb.trilhas.single.repescagens, 1);
      // reabrir/refazer não relê nem repesca (leitura salva)
      p.refazer(cap, tudo: true);
      await p.ocioso();
      expect(amb.trilhas.single.repescagens, 1);
      amb.apagar();
    });
  });
}
