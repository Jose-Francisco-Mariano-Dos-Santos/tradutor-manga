import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/nucleo/diagramador.dart';
import 'dart:math' as math;

import 'package:tradutor_manga/nucleo/fonte.dart';
import 'package:tradutor_manga/nucleo/imagem.dart';
import 'package:tradutor_manga/nucleo/mascara.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/texto.dart';

void main() {
  group('traduzirSfx', () {
    test('casos do plano', () {
      expect(traduzirSfx('쾅!', 'ko', 'pt'), 'BUM!');
      expect(traduzirSfx('두근두근', 'ko', 'pt'), 'TUM-TUM');
      expect(traduzirSfx('ドーン', 'ja', 'pt'), 'BUM');
      expect(traduzirSfx('ゴゴゴゴ', 'ja', 'pt'), '');
      expect(traduzirSfx('ㅋㅋㅋㅋ', 'ko', 'es'), 'JAJAJA');
      expect(traduzirSfx('哈哈哈', 'zh', 'pt'), 'HAHAHA');
      expect(traduzirSfx('BOOM!', 'en', 'pt'), 'BUM!');
      expect(traduzirSfx('엥?', 'ko', 'pt'), 'HÃ?');
      expect(traduzirSfx('응?', 'ko', 'pt'), isNull);
      expect(traduzirSfx('안녕하세요', 'ko', 'pt'), isNull);
      expect(traduzirSfx('どきどき', 'ja', 'pt'), 'TUM-TUM'); // hiragana vira katakana
    });
  });

  test('limparOcr', () {
    expect(limparOcr('안녕 l 하세요ㅋㅋㅋㅋㅋㅋ', 'ko'), '안녕 하세요ㅋㅋㅋ');
    expect(limparOcr('| THINK SO', 'en'), 'I THINK SO');
    expect(limparOcr('10000원', 'ko'), '10000원');
  });

  test('pareceFrase / valeTraduzir', () {
    expect(pareceFrase('쿵쿵쿵쿵쿵', 'ko'), isFalse);
    expect(pareceFrase('여기는 출입 금지', 'ko'), isTrue);
    expect(valeTraduzir('...!'), isFalse);
    expect(valeTraduzir('a'), isFalse);
    expect(valeTraduzir('ーー'), isFalse);
    expect(valeTraduzir('뭐?'), isTrue);
  });

  test('alturaEstimada divide caixa de várias linhas', () {
    final l = Linha(178, 198, 345, 272, '안녕하세요 반가워요');
    expect(l.corpo, inInclusiveRange(12, 22));
  });

  test('arrumarTraducao', () {
    expect(arrumarTraducao('"olá !"', 'x', 'normal', false), 'olá!');
    expect(arrumarTraducao('olá', 'x', 'auto', true), 'OLÁ');
  });

  test('ordemDeLeitura japonês: direita para a esquerda', () {
    final a = Grupo([Linha(10, 10, 60, 40, 'a')]);
    final b = Grupo([Linha(200, 12, 260, 42, 'b')]);
    expect(ordemDeLeitura([a, b], 'ja').first, same(b));
    expect(ordemDeLeitura([a, b], 'ko').first, same(a));
  });

  group('máscaras', () {
    test('propagar 4-vizinhos e preencherBuracos', () {
      final ok = Mascara(5, 5);
      for (var i = 0; i < 25; i++) {
        ok.d[i] = 1;
      }
      ok.set(2, 0, false);
      ok.set(2, 1, false);
      ok.set(2, 2, false);
      ok.set(2, 3, false);
      ok.set(2, 4, false); // parede no meio
      final s = Mascara(5, 5)..set(0, 0);
      final r = propagar(ok, s);
      expect(r.soma, 10);
      final anel = Mascara(5, 5);
      for (var y = 1; y < 4; y++) {
        for (var x = 1; x < 4; x++) {
          anel.set(x, y, !(x == 2 && y == 2));
        }
      }
      expect(preencherBuracos(anel).soma, 9);
    });

    test('dilatar = distância de Manhattan', () {
      final m = Mascara(9, 9)..set(4, 4);
      expect(dilatar(m, 1).soma, 5);
      expect(dilatar(m, 2).soma, 13);
      expect(dilatar(m, 0).soma, 1);
    });

    test('rotular', () {
      final m = Mascara(6, 3);
      m.set(0, 0);
      m.set(1, 0);
      m.set(4, 0);
      m.set(4, 1);
      m.set(0, 2);
      final (n, rot) = rotular(m);
      expect(n, 4); // fundo + 3 componentes
      expect(rot[0], 1);
      expect(rot[4], 2);
    });
  });

  test('encaixar: tradução longa num balão pequeno cabe com letra menor', () {
    final area = Mascara(160, 120);
    for (var y = 0; y < 120; y++) {
      for (var x = 0; x < 160; x++) {
        final a = (y - 60) / 55, b = (x - 80) / 75;
        if (a * a + b * b <= 1) area.set(x, y);
      }
    }
    final reg = Regiao(0, 0, area, area, true);
    final p = Diagramador(Medidor.aproximado()).encaixar(
        'Esta é uma tradução bem comprida que precisa caber no balão pequeno', reg, [(80, 60)], 8, 40, 3);
    expect(p.balaoExtra, isNull);
    expect(p.transbordou, isFalse);
    expect(p.linhas.length, greaterThan(2));
  });

  test('colarCurtas', () {
    expect(colarCurtas(['vou', 'a', 'casa', 'de', 'praia']), ['vou', 'a casa', 'de praia']);
  });

  test('estrutura por aglomerado = conta direta (300 casos aleatórios)', () {
    final rnd = math.Random(7);
    for (var caso = 0; caso < 300; caso++) {
      final w = 20 + rnd.nextInt(150), h = 20 + rnd.nextInt(150);
      final tinta = Mascara(w, h);
      final dens = 0.2 + rnd.nextDouble() * 0.4;
      for (var i = 0; i < w * h; i++) {
        tinta.d[i] = rnd.nextDouble() < dens ? 1 : 0;
      }
      final rects = <(int, int, int, int)>[];
      for (var k = 0; k < rnd.nextInt(6); k++) {
        final x = rnd.nextInt(w), y = rnd.nextInt(h);
        rects.add((x, y, math.min(w, x + 3 + rnd.nextInt(50)), math.min(h, y + 3 + rnd.nextInt(40))));
      }
      final perto = Mascara(w, h);
      for (final (a, b, c, d) in rects) {
        for (var y = b; y < d; y++) {
          for (var x = a; x < c; x++) {
            perto.set(x, y);
          }
        }
      }
      final direto = propagar(tinta, tinta.menos(perto));
      expect(estrutura(tinta, rects).d, direto.d, reason: 'caso $caso');
    }
  });

  test('escritaProvavel: kana = japonês, hangul = coreano, só ideogramas = chinês', () {
    // o que o OCR chinês leu na página japonesa real
    expect(escritaProvavel(['その後:', 'それでは', '異界之减ぼ山大後']), 'ja');
    // o que o OCR japonês leu (bem mais texto, ainda japonês)
    expect(escritaProvavel(['勇者ア レクシアは', 'カルロと幸せな家庭を', '縦いたという']), 'ja');
    expect(escritaProvavel(['안녕하세요', '같이 가자!']), 'ko');
    expect(escritaProvavel(['我們一起去吧', '今天天氣很好']), 'zh');
    expect(escritaProvavel(['Hello there', 'OK']), isNull); // sem texto asiático
    expect(escritaProvavel(['山']), isNull); // pouco para dizer
    expect(escritaCombina('zh-tw', 'zh'), isTrue);
    expect(escritaCombina('zh', 'ja'), isFalse);
    expect(escritaCombina('ja', 'ja'), isTrue);
  });

  group('REGRESSÃO: narração vertical em colunas (página real)', () {
    // 3 colunas alinhadas no topo; a da esquerda, sobre a capa clara, virava "balão"
    Linha col(int x1, int x2, int y2, String t) => Linha(x1, 1371, x2, y2, t);
    test('coluna tomada por balão volta para a narração vizinha', () {
      final r = juntarColunasAlinhadas([
        Grupo([col(233, 260, 1518, '築いたという')], 'balao'),
        Grupo([col(262, 291, 1620, 'カルロと幸せな家庭を'), col(293, 322, 1570, '勇者アレクシアは')], 'arte'),
      ]);
      expect(r, hasLength(1));
      expect(r.single.tipo, 'arte');
      expect(r.single.linhas, hasLength(3));
      expect(r.single.regiao, isNull); // área recalculada fora de balão
    });

    test('dois balões lado a lado não se juntam; colunas desalinhadas ou longe também não', () {
      final balao = [
        Grupo([col(233, 260, 1518, 'a')], 'balao'),
        Grupo([col(262, 291, 1620, 'b')], 'balao'),
      ];
      expect(juntarColunasAlinhadas(balao), hasLength(2));
      final desalinhadas = [
        Grupo([Linha(403, 1182, 432, 1379, '異界を減ばした後')], 'arte'),
        Grupo([col(433, 460, 1600, 'x')], 'arte'), // começa 189 px abaixo
      ];
      expect(juntarColunasAlinhadas(desalinhadas), hasLength(2));
      final longe = [
        Grupo([col(100, 128, 1500, 'a')], 'arte'),
        Grupo([col(200, 228, 1500, 'b')], 'arte'),
      ];
      expect(juntarColunasAlinhadas(longe), hasLength(2));
    });

    test('narração horizontal alinhada à esquerda também junta', () {
      final r = juntarColunasAlinhadas([
        Grupo([Linha(60, 100, 400, 124, 'THAT DAY')], 'balao'),
        Grupo([Linha(60, 130, 330, 154, 'EVERYTHING CHANGED')], 'liso'),
      ]);
      expect(r.single.tipo, 'liso');
    });
  });
}
