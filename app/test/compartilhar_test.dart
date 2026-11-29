// Fase 7: pacote do app (.cbz com tradutor.json), link na Wi-Fi (servidor
// real no loopback) e sincronia entre duas bibliotecas.
//
// Só `test()` (sem testWidgets): o binding de widgets bloqueia o HTTP real.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tradutor_manga/dados/biblioteca.dart';
import 'package:tradutor_manga/dados/pacote.dart';
import 'package:tradutor_manga/nucleo/motor.dart';
import 'package:tradutor_manga/servicos/compartilhar/cliente.dart';
import 'package:tradutor_manga/servicos/compartilhar/servidor.dart';
import 'package:tradutor_manga/servicos/processador.dart';

import 'fakes.dart';

/// Capítulo com 3 páginas: 1 e 2 "traduzidas" (tile + OCR), 3 pendente.
Future<Capitulo> capituloTraduzido(Biblioteca bib, String nome) async {
  final c = (await bib.importar(nome, [
    for (var i = 1; i <= 3; i++) Entrada('p$i.png', () async => png(40 + i, 60)),
  ], const Config(origem: 'ko', destino: 'pt')))!;
  for (final k in ['001', '002']) {
    File('${c.dir.path}/${k}_0.jpg').writeAsBytesSync(utf8.encode('traduzida $nome $k'));
    c.tiles[k] = 1;
    c.paginas[k] = 'ok';
    Directory('${c.dir.path}/ocr').createSync(recursive: true);
    File('${c.dir.path}/ocr/$k.json').writeAsStringSync('[]');
  }
  c.status = 'pronto';
  c.salvar();
  return c;
}

void main() {
  late Directory dir;
  late Biblioteca a, b;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('compartilhar_');
    a = Biblioteca(Directory('${dir.path}/a'));
    b = Biblioteca(Directory('${dir.path}/b'));
  });
  tearDown(() => dir.deleteSync(recursive: true));
  Directory tmp() => dir.createTempSync('tmp');

  group('pacote', () {
    test('ida e volta: pasta, favorito, ordem, OCR e tiles, sem traduzir de novo', () async {
      final c = await capituloTraduzido(a, 'Solo Leveling 12');
      final serie = a.indice.criarPasta('Solo Leveling', cor: 0xFF4CAF50);
      final temp = a.indice.criarPasta('Temporada 2', paiId: serie.id);
      a.indice.mover(capitulos: [c.nome], destino: temp.id);
      a.indice.favoritar([c.nome], true);
      final f = await exportarPacote(a, c, tmp());

      // o que um leitor de .cbz comum vê: as traduzidas e a página sem tradução
      final arq = ZipDecoder().decodeBytes(f.readAsBytesSync());
      expect([for (final e in arq.files) if (!e.name.contains('/') && e.name != arquivoMeta) e.name],
          ['0001.jpg', '0002.jpg', '0003.png']);

      final r = await importarPacote(b, f.path);
      expect(r.novos, ['Solo Leveling 12']);
      final d = b.capitulo('Solo Leveling 12')!;
      expect(d.id, c.id);
      expect(d.modificado, c.modificado); // não conta como mudança: não volta para o outro lado
      expect(d.criado, c.criado);
      expect(d.paginas, {'001': 'ok', '002': 'ok', '003': 'pendente'});
      expect(d.status, 'fila'); // a página pendente é traduzida deste lado
      expect(d.dims, c.dims);
      expect(d.cfg.origem, 'ko');
      for (final k in c.chaves) {
        expect(d.orig(k).readAsBytesSync(), c.orig(k).readAsBytesSync());
        expect(d.arquivos[k]!.nome, c.arquivos[k]!.nome);
      }
      expect(utf8.decode(d.arquivosTraduzidos('002').single.readAsBytesSync()), 'traduzida Solo Leveling 12 002');
      expect(File('${d.dir.path}/ocr/001.json').existsSync(), isTrue);
      expect([for (final p in b.indice.caminho(b.indice.pastaDe(d.nome))) p.nome], ['Solo Leveling', 'Temporada 2']);
      expect(b.indice.pastas.values.firstWhere((p) => p.nome == 'Solo Leveling').cor, 0xFF4CAF50);
      expect(b.indice.favorito(d.nome), isTrue);
      expect(b.raiz.listSync().where((e) => e.path.contains('.recebendo_')), isEmpty);
    });

    test('mesmo id: o mais recente vence e o local mantém nome e pasta', () async {
      final c = await capituloTraduzido(a, 'Cap 1');
      await importarPacote(b, (await exportarPacote(a, c, tmp())).path);
      final local = b.capitulo('Cap 1')!;
      final pastaB = b.indice.criarPasta('Minha');
      b.indice.mover(capitulos: ['Cap 1'], destino: pastaB.id);

      // igual: nada muda
      var r = await importarPacote(b, (await exportarPacote(a, c, tmp())).path);
      expect(r.iguais, ['Cap 1']);

      // mais novo lá: troca o conteúdo
      File('${c.dir.path}/001_0.jpg').writeAsStringSync('nova versão');
      c.modificado = local.modificado + 10;
      c.salvar(tocar: false);
      r = await importarPacote(b, (await exportarPacote(a, c, tmp())).path);
      expect(r.atualizados, ['Cap 1']);
      final novo = b.capitulo('Cap 1')!;
      expect(novo.arquivosTraduzidos('001').single.readAsStringSync(), 'nova versão');
      expect(novo.versao['001'], (local.versao['001'] ?? 0) + 1); // o leitor recarrega a imagem
      expect(b.indice.pastaDe('Cap 1'), pastaB.id);
      expect(b.capitulos().length, 1);

      // mais novo aqui: o de lá é ignorado
      novo.modificado = c.modificado + 100;
      novo.salvar(tocar: false);
      File('${c.dir.path}/001_0.jpg').writeAsStringSync('velha');
      r = await importarPacote(b, (await exportarPacote(a, c, tmp())).path);
      expect(r.iguais, ['Cap 1']);
      expect(b.capitulo('Cap 1')!.arquivosTraduzidos('001').single.readAsStringSync(), 'nova versão');
    });

    test('pasta em .zip de pacotes recria as subpastas', () async {
      final x = await capituloTraduzido(a, 'X 1'), y = await capituloTraduzido(a, 'Y 1');
      final p = a.indice.criarPasta('Obra'), q = a.indice.criarPasta('Extras', paiId: p.id);
      a.indice.mover(capitulos: [x.nome], destino: p.id);
      a.indice.mover(capitulos: [y.nome], destino: q.id);
      final zip = await a.exportarZipPasta(p.id, tmp(), pacote: true);
      expect(await ehPacote(zip.path), isTrue);
      final r = await importarPacote(b, zip.path);
      expect(r.novos.toSet(), {'X 1', 'Y 1'});
      expect([for (final p in b.indice.caminho(b.indice.pastaDe('Y 1'))) p.nome], ['Obra', 'Extras']);
      expect(b.indice.subpastas(null).length, 1); // "Obra" reaproveitada, não duplicada
    });

    test('pacote quebrado não deixa restos nem capítulo pela metade', () async {
      final c = await capituloTraduzido(a, 'Quebrado');
      final f = await exportarPacote(a, c, tmp());
      final arq = ZipDecoder().decodeBytes(f.readAsBytesSync());
      final sem = Archive();
      for (final e in arq.files) {
        if (e.name != '0002.jpg') sem.add(ArchiveFile.bytes(e.name, e.content));
      }
      f.writeAsBytesSync(ZipEncoder().encode(sem));
      final r = await importarPacote(b, f.path);
      expect(r.ignorados.single, contains('corrompido'));
      expect(b.capitulos(), isEmpty);
      expect(b.raiz.listSync().whereType<Directory>().where((d) => d.path.contains('.recebendo_')), isEmpty);
      expect(await ehPacote(c.orig('001').path), isFalse);
    });

    test('capítulo de antes da 1.9.0 ganha id fixo', () async {
      final c = await capituloTraduzido(a, 'Antigo');
      final j = jsonDecode(File('${c.dir.path}/estado.json').readAsStringSync()) as Map..remove('id');
      File('${c.dir.path}/estado.json').writeAsStringSync(jsonEncode(j));
      final id1 = Capitulo(c.dir).id;
      expect(id1, hasLength(16));
      expect(Capitulo(c.dir).id, id1);
    });
  });

  group('link na Wi-Fi', () {
    late ServidorCompartilhar srv;
    late String link;
    setUp(() async {
      await capituloTraduzido(a, 'Cap 7');
      srv = ServidorCompartilhar(a, tmp(), const Escopo(tudo: true), titulo: 'Meus mangás', maxErros: 3);
      await srv.iniciar(endereco: InternetAddress.loopbackIPv4);
      link = srv.link('127.0.0.1');
    });
    tearDown(() => srv.parar());

    test('navegador recebe a página; curl recebe o .cbz; token errado = 404', () async {
      final html = await http.get(Uri.parse(link), headers: {'Accept': 'text/html'});
      expect(html.body, contains('Cap 7.cbz'));
      expect(html.body, contains('tudo.zip'));

      final cbz = await http.get(Uri.parse(link), headers: {'Accept': '*/*'});
      expect(cbz.statusCode, 200);
      expect(cbz.headers['content-disposition'], contains('filename="Cap 7.cbz"'));
      expect(ZipDecoder().decodeBytes(cbz.bodyBytes).find(arquivoMeta), isNotNull);

      final errado = await http.get(Uri.parse(link.replaceRange(link.length - 4, null, 'AAAA')));
      expect(errado.statusCode, 404);
      expect(srv.registro.single, startsWith('Cap 7.cbz'));
    });

    test('tokens errados demais param o servidor', () async {
      for (var i = 0; i < 3; i++) {
        await http.get(Uri.parse('http://127.0.0.1:${srv.porta}/c/errado$i'));
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(srv.ativo, isFalse);
      expect(srv.motivoParada, contains('tentativas'));
    });

    test('sincronizar: baixa só o que mudou e leva a lixeira para o outro lado', () async {
      final amb = AmbienteFalso(nTrilhas: 1);
      final p = Processador(amb);
      await p.iniciar();
      final cli = ClienteCompartilhar();
      final uri = normalizarLink('abra: $link/ ')!;
      expect(uri.toString(), link);

      var plano = planejar(p.bib, await cli.lista(uri));
      expect(plano.novos.map((c) => c.nome), ['Cap 7']);
      final r = await p.sincronizar(uri, plano, cliente: cli);
      expect(r.novos, ['Cap 7']);
      await p.ocioso(); // a página pendente foi traduzida deste lado

      plano = planejar(p.bib, await cli.lista(uri));
      expect(plano.vazio, isTrue); // nada baixado de novo

      a.indice.paraLixeira(capitulos: ['Cap 7']);
      plano = planejar(p.bib, await cli.lista(uri));
      expect(plano.paraLixeira, ['Cap 7']);
      await p.sincronizar(uri, plano, cliente: cli);
      expect(p.bib.indice.naLixeira('Cap 7'), isTrue);
      cli.fechar();
      amb.raiz.deleteSync(recursive: true);
    });

    test('link expirado e sem conexão dão mensagem clara', () async {
      final cli = ClienteCompartilhar();
      await expectLater(cli.lista(Uri.parse('http://127.0.0.1:${srv.porta}/c/outro')),
          throwsA(isA<ErroCompartilhar>().having((e) => e.mensagem, 'mensagem', contains('expirado'))));
      final porta = srv.porta;
      await srv.parar();
      await expectLater(cli.lista(Uri.parse('http://127.0.0.1:$porta/c/x')),
          throwsA(isA<ErroCompartilhar>().having((e) => e.mensagem, 'mensagem', contains('mesma Wi-Fi'))));
      cli.fechar();
    });
  });
}
