// Preparação do texto para o tradutor, com casos reais de um capítulo
// (OCR do ML Kit no moto g75; traduções medidas no mesmo aparelho).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_manga/nucleo/dicionario.dart';
import 'package:tradutor_manga/nucleo/modelos.dart';
import 'package:tradutor_manga/nucleo/texto.dart';

void main() {
  final dic = Dicionario(Uint8List.fromList(gzip.decode(File('assets/dicionario/ingles.txt.gz').readAsBytesSync())));

  group('REGRESSÃO "Where am I?.." -> "Onde eu sou?"', () {
    test('pontuação de scanlation sai antes de traduzir', () {
      expect(textoParaTraducao('Where am I?..'), 'Where am I?');
      expect(textoParaTraducao('Could it be?.. Xiao ying'), 'Could it be? Xiao ying');
      expect(textoParaTraducao('master\'s teachings!. To be honest'), 'master\'s teachings! To be honest');
      expect(textoParaTraducao('Burp haa-not bad, not bad at all~'), 'Burp haa-not bad, not bad at all');
      expect(textoParaTraducao('Wow~ what a huge crowd!'), 'Wow what a huge crowd!');
      expect(textoParaTraducao('Ngh...'), 'Ngh...'); // reticências normais ficam
    });

    test('o "~" do fim volta na tradução', () {
      expect(restaurarTraducao('not bad at all~', 'nada mal'), 'nada mal~');
      expect(restaurarTraducao('Ouch...', 'Ai...'), 'Ai...');
      expect(restaurarTraducao('oi~', 'olá~'), 'olá~');
    });

    test('o balão real chega ao tradutor como "Where am I?"', () {
      final g = Grupo([Linha(419, 8738, 716, 8777, 'WHERE AM I?..')]);
      expect(textoParaTraducao(montarOriginal(g, 'en', dic)), 'Where am I?');
    });
  });

  group('dicionário', () {
    test('busca binária', () {
      expect(dic.tamanho, greaterThan(300000));
      for (final w in ['where', 'difficult', 'succubus', 'hypocrisy', 'a' * 1, 'zzz']) {
        expect(dic.tem(w), w == 'where' || w == 'difficult' || w == 'succubus' || w == 'hypocrisy', reason: w);
      }
      final pequeno = Dicionario.dePalavras(['b', 'a', 'c']);
      expect([pequeno.tem('a'), pequeno.tem('b'), pequeno.tem('c'), pequeno.tem('d')], [true, true, true, false]);
    });
  });

  group('correção do OCR em inglês (erros reais)', () {
    final casos = {
      'IT\'S QUITE DIFPICULT TO MOVE': 'IT\'S QUITE DIFFICULT TO MOVE',
      'HOW YOU WERE BEPORE,': 'HOW YOU WERE BEFORE,',
      'YOU WRETEHED WOMAN!': 'YOU WRETCHED WOMAN!',
      'WELCONME...': 'WELCOME...',
      'MY PRIDE AS A SUECUBUS!': 'MY PRIDE AS A SUCCUBUS!',
      'THIS MASK OF HYPOGRISY!': 'THIS MASK OF HYPOCRISY!',
      "DON'T ERPECT ME": "DON'T EXPECT ME",
      'ILIKE THE WAY': 'I LIKE THE WAY',
      'I\'M SO HUNGRYI CAN EAT A HORSE': 'I\'M SO HUNGRY I CAN EAT A HORSE',
      'BE GRATEFUL, OKAYI': 'BE GRATEFUL, OKAY!',
      'THE LECTURE YOU GAVE NME': 'THE LECTURE YOU GAVE ME',
      "DON'T OU?": "DON'T YOU?",
      'FINE! VOu LIKE': 'FINE! You LIKE',
      'RUSH PORWARD WITHOUT': 'RUSH FORWARD WITHOUT',
      'HOW DOI PUT IT?': 'HOW DO I PUT IT?',
      "I'UE BEEN NICE TO VOU, HAVEN'T I?": "I'VE BEEN NICE TO YOU, HAVEN'T I?",
      'IUE EVEN GOT': "I'VE EVEN GOT",
      'UIOLENT ANGEL': 'VIOLENT ANGEL',
      'HAUING BRAIN CRAMPS': 'HAVING BRAIN CRAMPS',
      'NO GHEST, NO LOOKS': 'NO CHEST, NO LOOKS',
      'INJURY FRON THIS': 'INJURY FROM THIS',
    };
    for (final e in casos.entries) {
      test(e.key, () => expect(corrigirOcrIngles(e.key, dic), e.value));
    }

    test('palavras certas, nomes e números não mudam', () {
      for (final t in [
        'XIAO YING, ARE YOU', 'LADY SHAN SHAN', 'CHAPTER 136', 'NOT BAD, NOT BAD AT ALL~', 'I-I WANNA PLAY AGAIN!',
        // erros que uma versão anterior do corretor cometia neste capítulo:
        'OF THE NOBLE ANGEL-SAMA', 'SAMA WHO GRACED US', 'BURP HAA-', '"ORE-SAMA" IN JAPANESE', 'AH-CHOO',
        'CONSIDER THE CONSE-QUENCES', 'JORK', 'BUT THI, IS', 'RUSH FORWARD',
      ]) {
        expect(corrigirOcrIngles(t, dic), t);
      }
    });
  });
}
