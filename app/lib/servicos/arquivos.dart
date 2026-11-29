// Hora de modificação (≈ hora do download) dos arquivos escolhidos.
// Imagens baixadas com nome aleatório (UUID) só ficam em ordem por ela; o
// seletor copia o arquivo para o cache e a data original se perde, então ela
// é lida no Android direto do arquivo original (MainActivity.kt).
import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

const _canal = MethodChannel('tradutor/arquivos');

/// Uma data (ms) por arquivo, na mesma ordem; null quando não deu para saber.
Future<List<int?>> datasDosArquivos(List<PlatformFile> arquivos) async {
  final uris = [
    for (final f in arquivos) (f is AndroidPlatformFile ? f.safHandle?.uri : null) ?? f.uri,
  ];
  if (Platform.isAndroid) {
    try {
      final r = await _canal.invokeListMethod<int?>('datas', {'uris': [for (final u in uris) u.toString()]});
      if (r != null && r.length == arquivos.length) return r;
    } catch (_) {}
  }
  return [
    for (final u in uris)
      u.scheme == 'file' && File(u.toFilePath()).existsSync()
          ? File(u.toFilePath()).lastModifiedSync().millisecondsSinceEpoch
          : null
  ];
}
