// Balão dividido entre duas páginas (fase 9c): achar as metades, parear,
// traduzir como uma frase e repartir; na esteira, sem travar.
import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/nucleo/emenda.dart';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/mascara.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/processador.dart';

import 'fakes.dart';

Grupo _g(String t, int x1, int y1, int x2, int y2, {Regiao? regiao}) =>
    Grupo([Linha(x1, y1, x2, y2, t)], regiao == null ? 'liso' : 'balao', const [255, 255, 255], regiao)..original = t;

// página branca (o fundo das falas)
Analise _analise(int w, int h, List<Grupo> gs) => Analise(Img.vazia(w, h)..px.fillRange(0, w * h * 3, 255),
    const Config(origem: 'ko', destino: 'pt'), const [], gs, {}, gs, const []);

void main() {
  group('achar e parear', () {
    test('balão que encosta na borda de baixo (região toca a última linha) e texto colado na de cima', () {
      final m = Mascara(200, 100)..d.fillRange(0, 200 * 100, 1);
      final a = _analise(800, 1000, [
        _g('안녕', 300, 930, 400, 960, regiao: Regiao(250, 900, m, null, true)), // região vai até y=999
        _g('그래', 100, 10, 200, 40), // a 10 px da borda de cima (letra de 30)
        _g('뭐야', 100, 500, 200, 530), // no meio: não
      ]);
      final b = falasNaBorda(a);
      expect(b.map((x) => (x.texto, x.embaixo)), [('안녕', true), ('그래', false)]);
      expect(b.first.x1, closeTo(300 / 800, 1e-9));
    });

    test('análise de verdade: balão branco cortado pela borda de baixo da página', () {
      final img = Img.vazia(400, 300);
      void ret(int x0, int y0, int x1, int y1, int v) {
        for (var y = y0; y < y1; y++) {
          img.px.fillRange((y * 400 + x0) * 3, (y * 400 + x1) * 3, v);
        }
      }

      ret(0, 0, 400, 300, 110); // fundo cinza
      ret(96, 196, 304, 300, 0); // contorno preto (sem a parte de baixo: cortado)
      ret(100, 200, 300, 300, 255); // balão branco até a borda
      ret(140, 215, 260, 241, 0); // "texto" a 59 px da borda: só a região do balão diz que foi cortado
      final a = analisar(img, [Linha(140, 215, 260, 241, '안녕하세요')], const Config(origem: 'ko', destino: 'pt'));
      expect(a.falas, hasLength(1));
      final b = falasNaBorda(a);
      expect(b.map((x) => x.embaixo), [true], reason: 'tipo ${a.falas.first.tipo}');
    });

    test('não é corte: contorno do balão entre o texto e a borda, ou frase terminada', () {
      final img = Img.vazia(400, 300)..px.fillRange(0, 400 * 300 * 3, 255);
      for (var x = 0; x < 400; x++) {
        img.px.fillRange(((285 * 400) + x) * 3, ((285 * 400) + x) * 3 + 3, 0); // contorno embaixo
      }
      final a = analisar(img, [Linha(140, 240, 260, 266, '안녕하세요')], const Config(origem: 'ko', destino: 'pt'));
      expect(falasNaBorda(a), isEmpty);
      final b = _analise(400, 300, [_g('안녕하세요.', 140, 270, 260, 296)]);
      expect(falasNaBorda(b), isEmpty, reason: 'termina em ponto');
    });

    test('pareia pela sobreposição horizontal (larguras diferentes já em fração)', () {
      const baixo = Borda('안녕', true, 0.30, 0.50);
      const outro = Borda('뭐', true, 0.80, 0.90);
      const cima = Borda('하세요', false, 0.35, 0.55);
      const longe = Borda('응', false, 0.00, 0.10);
      final p = parear([baixo, outro, const Borda('x', false, 0, 1)], [cima, longe, const Borda('y', true, 0, 1)]);
      expect(p, [(baixo, cima)]);
    });

    test('juntar: espaço no coreano, colado no japonês', () {
      expect(juntarFalas('안녕', '하세요', 'ko'), '안녕 하세요');
      expect(juntarFalas('それでは', 'また', 'ja'), 'それではまた');
    });

    test('repartir no espaço mais perto da proporção do original', () {
      expect(repartir('olá tudo bem com você', '안녕', '하세요'), ('olá tudo', 'bem com você'));
      expect(repartir('Sim', '네', '네'), ('Sim', '…'), reason: 'uma palavra só fica em cima');
    });
  });

  group('esteira', () {
    Future<(Processador, AmbienteFalso, Capitulo)> preparar(int paginas, int trilhas) async {
      final amb = AmbienteFalso(nTrilhas: trilhas);
      amb.motor.mapa['안녕 하세요'] = 'olá tudo bem com você';
      final p = Processador(amb);
      await p.iniciar();
      final cap = await p.bib.importar(
        'Cap',
        [for (var i = 1; i <= paginas; i++) Entrada('$i.png', () async => png(800, 1200))],
        const Config(origem: 'ko', destino: 'pt'),
      );
      for (final t in amb.trilhas) {
        t.bordas['00${paginas - 1}'] = [const Borda('안녕', true, 0.3, 0.5)];
        t.bordas['00$paginas'] = [const Borda('하세요', false, 0.35, 0.55)];
      }
      return (p, amb, cap!);
    }

    Map<String, String> final_(AmbienteFalso amb, String k) =>
        {for (final t in amb.trilhas) ...?t.finalizadas[k]};

    for (final trilhas in [1, 2]) {
      test('REGRESSÃO (9c): as duas metades vão juntas ao tradutor e cada página desenha a sua parte '
          '($trilhas trilha(s))', () async {
        final (p, amb, cap) = await preparar(3, trilhas); // emenda entre 002 e 003 (003 é puxada com 1 trilha)
        p.enfileirar(cap);
        await p.ocioso().timeout(const Duration(seconds: 10));
        expect(final_(amb, '002')['안녕'], 'olá tudo');
        expect(final_(amb, '003')['하세요'], 'bem com você');
        expect(cap.paginas.values.toSet(), {'ok'});
        expect(amb.motor.textos, contains('안녕 하세요'));
        expect(amb.motor.textos, isNot(contains('하세요')), reason: 'a metade de baixo não vai sozinha');
        amb.apagar();
      });
    }

    test('tradução da frase falhou: a de baixo traduz a sua metade sozinha (sem travar)', () async {
      final (p, amb, cap) = await preparar(2, 1);
      amb.motor.erro = Exception('sem rede');
      p.enfileirar(cap);
      await p.ocioso().timeout(const Duration(seconds: 10));
      expect(cap.paginas.values.toSet(), {'falha_traducao'});
      amb.apagar();
    });

    test('refazer só a de cima (a de baixo já pronta): traduz sozinha, sem esperar', () async {
      final (p, amb, cap) = await preparar(2, 1);
      p.enfileirar(cap);
      await p.ocioso();
      cap.paginas['001'] = 'pendente';
      p.enfileirar(cap);
      await p.ocioso().timeout(const Duration(seconds: 10));
      expect(final_(amb, '001')['안녕'], 'tradução de 안녕');
      expect(final_(amb, '002')['하세요'], 'bem com você', reason: 'a de baixo ficou como estava');
      amb.apagar();
    });
  });
}
