// Leitura de imagem ruim (fase 9): escala do OCR pela altura da letra,
// releitura ampliada na esteira.
import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/letra.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';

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
}
