// Escolher os arquivos de um capítulo.
//
// Android: seletor próprio (MainActivity.kt) que devolve, para cada arquivo,
// a hora de modificação do ORIGINAL (≈ hora do download) e a posição na
// seleção. Imagens baixadas com nome aleatório (UUID) só ficam em ordem por
// essa hora; o seletor genérico copia para o cache e a hora original se perde
// (a da cópia daria uma ordem falsa).
// PC: file_picker, que devolve o caminho do próprio arquivo (hora real).
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import '../dados/biblioteca.dart';
import 'bloqueio.dart';

const _canal = MethodChannel('tradutor/arquivos');

/// null = cancelado.
Future<List<Entrada>?> escolherArquivos() =>
    bloqueio.semBloquear(_escolher); // o seletor leva o app ao 2º plano: não pede a senha na volta

Future<List<Entrada>?> _escolher() async {
  if (Platform.isAndroid) {
    final r = await _canal.invokeListMethod<Map>('escolher');
    if (r == null || r.isEmpty) return null;
    return [for (final m in r) entradaDoSeletor(m)];
  }
  final arquivos = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const [
      'png', 'jpg', 'jpeg', 'webp', 'bmp', 'gif', 'zip', 'cbz', 'epub', 'pdf', 'tar', 'cbt', 'gz', 'tgz', 'bz2', //
      'tbz2', 'xz', 'txz', 'rar', 'cbr', '7z', 'cb7',
    ],
  );
  if (arquivos.isEmpty) return null;
  return [
    for (final f in arquivos)
      Entrada(f.name, f.readAsBytes, f.path,
          f.path != null && File(f.path!).existsSync() ? File(f.path!).lastModifiedSync().millisecondsSinceEpoch : null),
  ];
}

/// Um item devolvido pelo seletor do Android ({nome, caminho, data, selecao}).
Entrada entradaDoSeletor(Map m) {
  final caminho = m['caminho'] as String;
  return Entrada(m['nome'] as String, () => File(caminho).readAsBytes(), caminho, (m['data'] as num?)?.toInt());
}

/// Apaga as cópias feitas pelo seletor (depois de importar).
Future<void> limparCopias(List<Entrada> entradas) async {
  if (!Platform.isAndroid) return;
  for (final e in entradas) {
    final c = e.caminho;
    if (c != null && c.contains('/importar/')) {
      try {
        await File(c).delete();
      } catch (_) {}
    }
  }
}
