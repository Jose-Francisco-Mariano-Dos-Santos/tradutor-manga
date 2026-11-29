package com.tradutormanga.tradutor_manga

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Seletor de arquivos próprio (Android): para cada arquivo escolhido devolve
 * nome, hora de modificação do ORIGINAL (≈ hora do download) e posição na
 * seleção. Imagens baixadas com nome aleatório (UUID) só ficam em ordem pela
 * hora do download; o seletor genérico copia para o cache e essa hora se perde.
 * O conteúdo é copiado em fluxo para o cache (o Dart lê como arquivo comum,
 * inclusive .cbz grande sem carregar tudo na memória).
 */
class MainActivity : FlutterFragmentActivity() { // Fragment: exigido pela biometria (local_auth)
    private var pendente: MethodChannel.Result? = null

    companion object {
        private const val PEDIDO_ESCOLHER = 4417
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tradutor/arquivos")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "escolher" -> escolher(result)
                    else -> result.notImplemented()
                }
            }
        // senha ligada: o conteúdo some da tela de apps recentes (e de capturas)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tradutor/janela")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "seguro" -> {
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun escolher(result: MethodChannel.Result) {
        if (pendente != null) {
            result.error("ocupado", "já há uma escolha de arquivos aberta", null)
            return
        }
        pendente = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("image/*", "application/zip", "application/x-cbz", "application/vnd.comicbook+zip",
                    "application/pdf", "application/epub+zip", "application/x-tar", "application/x-cbt",
                    "application/gzip", "application/x-gzip", "application/x-compressed-tar", "application/x-bzip2",
                    "application/x-bzip-compressed-tar", "application/x-xz", "application/x-xz-compressed-tar",
                    // .rar/.7z: só para mostrar a mensagem de "não suportado"
                    "application/vnd.rar", "application/x-rar-compressed", "application/vnd.comicbook-rar",
                    "application/x-7z-compressed", "application/octet-stream")
            )
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        }
        @Suppress("DEPRECATION")
        startActivityForResult(intent, PEDIDO_ESCOLHER)
    }

    @Deprecated("API do Activity usada pelo FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PEDIDO_ESCOLHER) return
        val result = pendente ?: return
        pendente = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(emptyList<Any>())
            return
        }
        val uris = mutableListOf<Uri>()
        val clip = data.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)   // ordem da seleção
        } else {
            data.data?.let { uris.add(it) }
        }
        // copiar pode demorar (capítulo grande): fora da thread da interface
        Thread {
            val pasta = File(cacheDir, "importar").apply { deleteRecursively(); mkdirs() }
            val saida = uris.mapIndexedNotNull { i, uri ->
                try {
                    val nome = nomeDe(uri) ?: "arquivo_$i"
                    val destino = File(pasta, "%04d_%s".format(i, nome.replace('/', '_')))
                    contentResolver.openInputStream(uri)?.use { ent ->
                        destino.outputStream().use { ent.copyTo(it, 1 shl 16) }
                    } ?: return@mapIndexedNotNull null
                    mapOf("nome" to nome, "caminho" to destino.absolutePath, "data" to dataDe(uri), "selecao" to i)
                } catch (e: Exception) {
                    null
                }
            }
            runOnUiThread { result.success(saida) }
        }.start()
    }

    private fun nomeDe(uri: Uri): String? = try {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst() && !c.isNull(0)) c.getString(0) else null
        }
    } catch (e: Exception) {
        null
    }

    /** Modificação do arquivo original em ms (≈ hora do download), ou null. */
    private fun dataDe(uri: Uri): Long? {
        for (coluna in listOf(DocumentsContract.Document.COLUMN_LAST_MODIFIED, MediaStore.MediaColumns.DATE_MODIFIED)) {
            try {
                contentResolver.query(uri, arrayOf(coluna), null, null, null)?.use { c ->
                    if (c.moveToFirst() && !c.isNull(0)) {
                        val v = c.getLong(0)
                        if (v > 0) return if (coluna == MediaStore.MediaColumns.DATE_MODIFIED) v * 1000 else v
                    }
                }
            } catch (e: Exception) {
                // coluna não existe neste provedor: tenta a próxima
            }
        }
        return null
    }
}
