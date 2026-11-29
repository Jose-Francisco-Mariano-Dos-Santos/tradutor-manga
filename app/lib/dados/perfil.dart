// Perfil (perfil.json + foto) e registro de atividade (eventos.jsonl, só
// de acréscimo: gravar custa uma linha). As estatísticas saem do registro.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class Perfil {
  final Directory pasta;
  final DateTime Function() agora;
  String nome = '';
  String descricao = '';
  DateTime criado;
  String? _foto; // nome do arquivo da foto na pasta

  Perfil(this.pasta, {DateTime Function()? agora})
      : agora = agora ?? DateTime.now,
        criado = (agora ?? DateTime.now)() {
    try {
      final j = jsonDecode(File('${pasta.path}/perfil.json').readAsStringSync()) as Map;
      nome = j['nome'] as String? ?? '';
      descricao = j['descricao'] as String? ?? '';
      criado = DateTime.fromMillisecondsSinceEpoch(j['criado'] as int);
      _foto = j['foto'] as String?;
    } catch (_) {
      salvar(); // 1ª vez: a data de criação fica gravada
    }
  }

  File? get foto => _foto == null ? null : File('${pasta.path}/$_foto');

  void salvar() {
    pasta.createSync(recursive: true);
    File('${pasta.path}/perfil.json').writeAsStringSync(jsonEncode({
      'nome': nome,
      'descricao': descricao,
      'criado': criado.millisecondsSinceEpoch,
      if (_foto != null) 'foto': _foto,
    }));
  }

  void editar({String? nome, String? descricao}) {
    if (nome != null) this.nome = nome.trim();
    if (descricao != null) this.descricao = descricao.trim();
    salvar();
  }

  /// Foto (PNG, JPEG, GIF/WebP animados ficam animados). Nome novo a cada
  /// troca: a tela não mostra a antiga do cache de imagens.
  void definirFoto(Uint8List? bytes, String extensao) {
    final antiga = foto;
    if (bytes == null) {
      _foto = null;
    } else {
      final ext = extensao.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
      _foto = 'perfil_foto_${agora().millisecondsSinceEpoch}.${ext.isEmpty ? 'img' : ext}';
      File('${pasta.path}/$_foto').writeAsBytesSync(bytes, flush: true);
    }
    if (antiga != null && antiga.existsSync() && antiga.path != foto?.path) antiga.deleteSync();
    salvar();
  }
}

/// Tipos de evento.
const tiposEvento = ['lido', 'traduzido', 'favoritado', 'compartilhado'];

class Evento {
  final String tipo, capitulo;
  final DateTime quando;
  final int paginas;
  Evento(this.tipo, this.capitulo, this.quando, [this.paginas = 0]);
}

/// Faixas da tela de perfil: rótulo -> dias (null = desde o início).
const faixasPerfil = <String, int?>{'Hoje': 1, '7 dias': 7, '30 dias': 30, '1 ano': 365, 'Tudo': null};

class Resumo {
  int lidos = 0, paginasLidas = 0, traduzidos = 0, paginasTraduzidas = 0, favoritados = 0, compartilhados = 0;
}

class Eventos {
  final File arquivo;
  final DateTime Function() agora;
  final _lista = <Evento>[];

  Eventos(this.arquivo, {DateTime Function()? agora}) : agora = agora ?? DateTime.now {
    try {
      for (final l in const LineSplitter().convert(arquivo.readAsStringSync())) {
        try {
          final j = jsonDecode(l) as Map;
          _lista.add(Evento(j['t'] as String, j['c'] as String, DateTime.fromMillisecondsSinceEpoch(j['q'] as int),
              j['p'] as int? ?? 0));
        } catch (_) {} // linha cortada (app fechado no meio): ignora
      }
    } catch (_) {}
  }

  List<Evento> get todos => List.unmodifiable(_lista);

  void registrar(String tipo, String capitulo, {int paginas = 0}) {
    assert(tiposEvento.contains(tipo));
    final e = Evento(tipo, capitulo, agora(), paginas);
    _lista.add(e);
    arquivo.parent.createSync(recursive: true);
    arquivo.writeAsStringSync(
        '${jsonEncode({'t': tipo, 'c': capitulo, 'q': e.quando.millisecondsSinceEpoch, if (paginas > 0) 'p': paginas})}\n',
        mode: FileMode.append,
        flush: true);
  }

  /// Já foi registrado [tipo] para [capitulo]? (o "lido" conta uma vez)
  bool tem(String tipo, String capitulo) => _lista.any((e) => e.tipo == tipo && e.capitulo == capitulo);

  /// Números dos últimos [dias] (24 h cada, contando de agora); null = tudo.
  Resumo resumo(int? dias) {
    final desde = dias == null ? null : agora().subtract(Duration(days: dias));
    final r = Resumo();
    for (final e in _lista) {
      if (desde != null && e.quando.isBefore(desde)) continue;
      switch (e.tipo) {
        case 'lido':
          r.lidos++;
          r.paginasLidas += e.paginas;
        case 'traduzido':
          r.traduzidos++;
          r.paginasTraduzidas += e.paginas;
        case 'favoritado':
          r.favoritados++;
        case 'compartilhado':
          r.compartilhados++;
      }
    }
    return r;
  }
}
