// Organização da biblioteca (biblioteca.json): pastas aninhadas com nome,
// cor e capa; para cada capítulo, a pasta, se é favorito e quando foi para a
// lixeira. Os capítulos continuam cada um na sua pasta em disco — o índice
// só diz onde eles aparecem (mover é instantâneo, nada é copiado).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

/// Cores oferecidas para as pastas (ARGB).
const coresPasta = [0xFF607D8B, 0xFFE94560, 0xFFFF9800, 0xFFFFC107, 0xFF4CAF50, 0xFF00BCD4, 0xFF3F51B5, 0xFF9C27B0];

/// Dias na lixeira antes de apagar de vez.
const diasNaLixeira = 30;

class Pasta {
  final String id;
  String nome;
  int cor;
  String? paiId; // null = raiz
  bool capaPropria; // imagem escolhida (senão: 1ª página do 1º capítulo)
  Pasta(this.id, this.nome, {this.cor = 0xFF607D8B, this.paiId, this.capaPropria = false});

  Map<String, Object?> toJson() => {'nome': nome, 'cor': cor, 'pai': paiId, if (capaPropria) 'capa': true};
  static Pasta fromJson(String id, Map j) =>
      Pasta(id, j['nome'] as String? ?? 'Pasta', cor: j['cor'] as int? ?? coresPasta.first, paiId: j['pai'] as String?,
          capaPropria: j['capa'] == true);
}

class InfoCapitulo {
  String? pastaId;
  bool favorito;
  double? apagadoEm; // segundos (epoch); null = fora da lixeira
  InfoCapitulo({this.pastaId, this.favorito = false, this.apagadoEm});

  bool get naLixeira => apagadoEm != null;
  Map<String, Object?> toJson() => {
        if (pastaId != null) 'pasta': pastaId,
        if (favorito) 'fav': true,
        if (apagadoEm != null) 'lixo': apagadoEm,
      };
  static InfoCapitulo fromJson(Map j) =>
      InfoCapitulo(pastaId: j['pasta'] as String?, favorito: j['fav'] == true, apagadoEm: (j['lixo'] as num?)?.toDouble());
}

class Indice {
  final File arquivo;
  final DateTime Function() agora;
  final pastas = <String, Pasta>{};
  final caps = <String, InfoCapitulo>{};

  Indice(this.arquivo, {DateTime Function()? agora}) : agora = agora ?? DateTime.now {
    try {
      final j = jsonDecode(arquivo.readAsStringSync()) as Map;
      for (final e in (j['pastas'] as Map? ?? const {}).entries) {
        pastas['${e.key}'] = Pasta.fromJson('${e.key}', e.value as Map);
      }
      for (final e in (j['capitulos'] as Map? ?? const {}).entries) {
        caps['${e.key}'] = InfoCapitulo.fromJson(e.value as Map);
      }
    } catch (_) {}
    // pasta cujo pai sumiu (arquivo editado/corrompido) volta para a raiz
    for (final p in pastas.values) {
      if (p.paiId != null && !pastas.containsKey(p.paiId) || _ciclo(p)) p.paiId = null;
    }
    for (final c in caps.values) {
      if (c.pastaId != null && !pastas.containsKey(c.pastaId)) c.pastaId = null;
    }
  }

  bool _ciclo(Pasta p) {
    final vistos = <String>{};
    for (String? id = p.paiId; id != null; id = pastas[id]?.paiId) {
      if (id == p.id || !vistos.add(id)) return true;
    }
    return false;
  }

  void salvar() {
    arquivo.parent.createSync(recursive: true);
    final tmp = File('${arquivo.path}.tmp');
    tmp.writeAsStringSync(jsonEncode({
      'pastas': {for (final p in pastas.values) p.id: p.toJson()},
      'capitulos': {for (final e in caps.entries) if (e.value.toJson().isNotEmpty) e.key: e.value.toJson()},
    }), flush: true);
    tmp.renameSync(arquivo.path);
  }

  double get _agoraS => agora().millisecondsSinceEpoch / 1000;

  /// Migração e limpeza: capítulos novos (ou de antes das pastas) ficam na
  /// raiz; os que sumiram do disco saem do índice.
  void sincronizar(Iterable<String> existentes) {
    final s = existentes.toSet();
    final antes = caps.length;
    caps.removeWhere((k, _) => !s.contains(k));
    if (caps.length != antes) salvar();
  }

  InfoCapitulo info(String cap) => caps.putIfAbsent(cap, InfoCapitulo.new);

  // ---------------------------------------------------------------- pastas

  Pasta criarPasta(String nome, {String? paiId, int? cor}) {
    if (paiId != null && !pastas.containsKey(paiId)) throw ArgumentError.value(paiId, 'paiId');
    final r = math.Random();
    var id = '';
    do {
      id = List.generate(8, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[r.nextInt(36)]).join();
    } while (pastas.containsKey(id));
    final p = Pasta(id, _nomeLimpo(nome), cor: cor ?? coresPasta[pastas.length % coresPasta.length], paiId: paiId);
    pastas[id] = p;
    salvar();
    return p;
  }

  String _nomeLimpo(String nome) {
    final n = nome.trim().replaceAll(RegExp(r'\s+'), ' ');
    return n.isEmpty ? 'Nova pasta' : (n.length > 60 ? n.substring(0, 60) : n);
  }

  void editarPasta(String id, {String? nome, int? cor, bool? capaPropria}) {
    final p = pastas[id]!;
    if (nome != null) p.nome = _nomeLimpo(nome);
    if (cor != null) p.cor = cor;
    if (capaPropria != null) p.capaPropria = capaPropria;
    salvar();
  }

  /// Pastas de [paiId] (null = raiz), por nome.
  List<Pasta> subpastas(String? paiId) =>
      pastas.values.where((p) => p.paiId == paiId).toList()..sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));

  /// [id] e todas as pastas dentro dela, em qualquer nível.
  Set<String> descendentes(String id) {
    final r = {id};
    var mudou = true;
    while (mudou) {
      mudou = false;
      for (final p in pastas.values) {
        if (p.paiId != null && r.contains(p.paiId) && r.add(p.id)) mudou = true;
      }
    }
    return r;
  }

  /// Da raiz até [id] (para o caminho "Biblioteca › A › B").
  List<Pasta> caminho(String? id) {
    final r = <Pasta>[];
    for (var p = id == null ? null : pastas[id]; p != null; p = p.paiId == null ? null : pastas[p.paiId]) {
      r.insert(0, p);
      if (r.length > pastas.length) break;
    }
    return r;
  }

  /// Caminho [(nome, cor)] a partir da raiz (pacote de outro aparelho):
  /// reaproveita a pasta de mesmo nome em cada nível ou cria. Vazio = raiz.
  String? garantirCaminho(List<(String, int)> caminho) {
    String? pai;
    for (final (nome, cor) in caminho) {
      final limpo = _nomeLimpo(nome).toLowerCase();
      pai = subpastas(pai).where((p) => p.nome.toLowerCase() == limpo).firstOrNull?.id ??
          criarPasta(nome, paiId: pai, cor: cor).id;
    }
    return pai;
  }

  /// Capítulos (fora da lixeira) dentro de [id], em qualquer nível.
  List<String> capitulosEm(String id) {
    final ds = descendentes(id);
    return [for (final e in caps.entries) if (!e.value.naLixeira && ds.contains(e.value.pastaId)) e.key];
  }

  // ---------------------------------------------------------------- mover

  /// Põe capítulos e pastas em [destino] (null = raiz). Pasta para dentro de
  /// si mesma ou de uma subpasta sua: [StateError].
  void mover({Iterable<String> capitulos = const [], Iterable<String> pastasIds = const [], String? destino}) {
    if (destino != null && !pastas.containsKey(destino)) throw ArgumentError.value(destino, 'destino');
    for (final id in pastasIds) {
      if (destino != null && descendentes(id).contains(destino)) {
        throw StateError('não dá para mover "${pastas[id]!.nome}" para dentro dela mesma');
      }
    }
    for (final id in pastasIds) {
      pastas[id]!.paiId = destino;
    }
    for (final c in capitulos) {
      info(c).pastaId = destino;
    }
    salvar();
  }

  // ---------------------------------------------------------------- favoritos e lixeira

  void favoritar(Iterable<String> capitulos, bool fav) {
    for (final c in capitulos) {
      info(c).favorito = fav;
    }
    salvar();
  }

  /// Capítulos para a lixeira. Pastas: os capítulos de dentro (em qualquer
  /// nível) vão para a lixeira e as pastas somem.
  void paraLixeira({Iterable<String> capitulos = const [], Iterable<String> pastasIds = const []}) {
    final t = _agoraS;
    final todas = <String>{for (final id in pastasIds) ...descendentes(id)};
    final caps0 = {...capitulos, for (final id in pastasIds) ...capitulosEm(id)};
    for (final c in caps0) {
      final i = info(c);
      i.apagadoEm = t;
      if (todas.contains(i.pastaId)) i.pastaId = null; // ao restaurar, volta para a raiz
    }
    pastas.removeWhere((id, _) => todas.contains(id));
    salvar();
  }

  void restaurar(Iterable<String> capitulos) {
    for (final c in capitulos) {
      final i = info(c);
      i.apagadoEm = null;
      if (i.pastaId != null && !pastas.containsKey(i.pastaId)) i.pastaId = null;
    }
    salvar();
  }

  List<String> get lixeira => [for (final e in caps.entries) if (e.value.naLixeira) e.key];

  /// Na lixeira há mais de [diasNaLixeira] dias (para apagar de vez).
  List<String> vencidos() {
    final limite = _agoraS - diasNaLixeira * 86400;
    return [for (final e in caps.entries) if (e.value.naLixeira && e.value.apagadoEm! <= limite) e.key];
  }

  bool naLixeira(String cap) => caps[cap]?.naLixeira ?? false;
  bool favorito(String cap) => caps[cap]?.favorito ?? false;
  String? pastaDe(String cap) => caps[cap]?.pastaId;

  void esquecer(Iterable<String> capitulos) {
    for (final c in capitulos) {
      caps.remove(c);
    }
    salvar();
  }
}
