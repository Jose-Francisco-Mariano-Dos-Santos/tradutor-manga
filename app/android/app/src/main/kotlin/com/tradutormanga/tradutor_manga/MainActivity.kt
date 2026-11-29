package com.tradutormanga.tradutor_manga

import android.net.Uri
import android.provider.DocumentsContract
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Data de modificação (≈ hora do download) dos arquivos escolhidos:
        // imagens baixadas com nome aleatório só ficam em ordem por ela.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tradutor/arquivos")
            .setMethodCallHandler { call, result ->
                if (call.method != "datas") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val uris = call.argument<List<String>>("uris") ?: emptyList()
                result.success(uris.map { dataDe(it) })
            }
    }

    private fun dataDe(texto: String): Long? {
        val uri = try { Uri.parse(texto) } catch (e: Exception) { return null }
        if (uri.scheme == "file") return uri.path?.let { java.io.File(it).lastModified().takeIf { m -> m > 0 } }
        for (coluna in listOf(DocumentsContract.Document.COLUMN_LAST_MODIFIED, MediaStore.MediaColumns.DATE_MODIFIED)) {
            try {
                contentResolver.query(uri, arrayOf(coluna), null, null, null)?.use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) {
                        val v = c.getLong(0)
                        // DATE_MODIFIED do MediaStore vem em segundos
                        return if (coluna == MediaStore.MediaColumns.DATE_MODIFIED) v * 1000 else v
                    }
                }
            } catch (e: Exception) {
                // coluna não existe neste provedor: tenta a próxima
            }
        }
        return null
    }
}
