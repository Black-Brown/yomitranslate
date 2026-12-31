package com.yomitranslate.yomitranslate_browser

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.content.Intent
import android.app.Activity
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var pendingFile: File? = null
    private fun exportFile(path: String): File {
        val folder = File(cacheDir, "exports").canonicalFile
        val file = File(path).canonicalFile
        require(file.parentFile == folder && file.isFile)
        return file
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "yomitranslate/documents")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "stage" -> {
                            val name = call.argument<String>("name")!!
                            require(name.isNotEmpty() && name.length <= 128 && name == File(name).name && !name.contains(".."))
                            val bytes = call.argument<ByteArray>("bytes")!!
                            require(bytes.size <= 64 * 1024 * 1024)
                            io.execute {
                                try {
                                    val folder = File(cacheDir, "exports").apply { mkdirs() }
                                    folder.listFiles()?.filter { System.currentTimeMillis() - it.lastModified() > 86400000 }?.forEach { it.delete() }
                                    val file = File(folder, "${System.currentTimeMillis()}-$name")
                                    file.outputStream().use { it.write(bytes) }
                                    runOnUiThread { result.success(file.absolutePath) }
                                } catch (_: Exception) { runOnUiThread { result.error("storage", "No se pudo crear el archivo.", null) } }
                            }
                        }
                        "save" -> {
                            check(pending == null)
                            pendingFile = exportFile(call.argument<String>("path")!!)
                            pending = result
                            startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = call.argument<String>("mime")!!
                                putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                            }, 908)
                        }
                        "share" -> {
                            val file = exportFile(call.argument<String>("path")!!)
                            val uri = FileProvider.getUriForFile(this, "$packageName.exports", file)
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = call.argument<String>("mime")!!
                                putExtra(Intent.EXTRA_STREAM, uri)
                                clipData = android.content.ClipData.newRawUri("document", uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            startActivity(Intent.createChooser(intent, "Compartir documento"))
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    if (pending === result) { pending = null; pendingFile = null }
                    result.error("storage", "No se pudo abrir el selector de documentos.", null)
                }
            }
        val manager = getSystemService(ConnectivityManager::class.java)
        EventChannel(engine.dartExecutor.binaryMessenger, "yomitranslate/network")
            .setStreamHandler(object : EventChannel.StreamHandler {
                var callback: ConnectivityManager.NetworkCallback? = null
                override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
                    fun send() {
                        val validated = manager.getNetworkCapabilities(manager.activeNetwork)
                            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
                        runOnUiThread { sink.success(validated) }
                    }
                    callback = object : ConnectivityManager.NetworkCallback() {
                        override fun onAvailable(network: Network) = send()
                        override fun onLost(network: Network) = send()
                        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = send()
                    }
                    manager.registerDefaultNetworkCallback(callback!!)
                    send()
                }
                override fun onCancel(arguments: Any?) {
                    callback?.let { manager.unregisterNetworkCallback(it) }
                    callback = null
                }
            })
    }
    @Deprecated("Android activity callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 908) return
        val result = pending ?: return
        val file = pendingFile
        pending = null; pendingFile = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null || file == null) { result.success(false); return }
        io.execute {
            try {
                contentResolver.openOutputStream(uri, "wt").use { output ->
                    requireNotNull(output)
                    file.inputStream().use { it.copyTo(output) }
                }
                runOnUiThread { result.success(true) }
            } catch (_: Exception) { runOnUiThread { result.error("storage", "No se pudo guardar el documento.", null) } }
        }
    }

    override fun onDestroy() {
        pending?.let { it.success(false) }
        pending = null
        pendingFile = null
        io.shutdown()
        super.onDestroy()
    }
}
