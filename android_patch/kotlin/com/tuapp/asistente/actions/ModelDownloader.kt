package com.tuapp.asistente.actions

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import io.flutter.plugin.common.EventChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap

object ModelDownloader : EventChannel.StreamHandler {

    private var sink: EventChannel.EventSink? = null
    private val handler = Handler(Looper.getMainLooper())
    private val states = ConcurrentHashMap<String, Map<String, Any?>>()

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun emit(map: Map<String, Any?>) {
        states[map["modelId"] as String] = map
        handler.post { sink?.success(map) }
    }

    fun activeCount(): Int {
        return states.values.count { it["status"] == "downloading" }
    }

    fun getStates(): List<Any> {
        return states.values.toList()
    }

    private fun modelsDir(context: Context): File {
        val app = context.applicationContext
        val base = app.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: app.filesDir
        return File(base, "models").apply {
            if (!exists()) mkdirs()
        }
    }

    private fun safeFilename(raw: String): String {
        return File(raw).name.ifEmpty { "model.gguf" }
    }

    fun start(context: Context, modelId: String, url: String, filename: String, expectedBytes: Long) {
        val app = context.applicationContext
        val cleanName = safeFilename(filename)
        val dir = modelsDir(app)
        val dest = File(dir, cleanName)

        if (dest.exists() && expectedBytes > 0 && dest.length() == expectedBytes) {
            emit(
                mapOf(
                    "modelId" to modelId,
                    "status" to "complete",
                    "progress" to 1.0,
                    "receivedBytes" to dest.length(),
                    "totalBytes" to dest.length(),
                    "path" to dest.absolutePath
                )
            )
            return
        }

        val stat = dest.parentFile?.let { StatFs(it.path) }
        val free = stat?.availableBytes ?: 0L
        val need = (expectedBytes * 1.15).toLong() + 300L * 1024 * 1024
        if (expectedBytes > 0 && free < need) {
            emit(
                mapOf(
                    "modelId" to modelId,
                    "status" to "error",
                    "error" to "Espacio insuficiente: necesitas ${need / (1024 * 1024)} MB libres"
                )
            )
            return
        }

        emit(
            mapOf(
                "modelId" to modelId,
                "status" to "downloading",
                "progress" to 0.0,
                "receivedBytes" to 0L,
                "totalBytes" to expectedBytes
            )
        )

        val intent = Intent(app, ModelDownloadService::class.java).apply {
            action = ModelDownloadService.ACTION_START
            putExtra(ModelDownloadService.EXTRA_MODEL_ID, modelId)
            putExtra(ModelDownloadService.EXTRA_URL, url)
            putExtra(ModelDownloadService.EXTRA_FILENAME, cleanName)
            putExtra(ModelDownloadService.EXTRA_EXPECTED_BYTES, expectedBytes)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            app.startForegroundService(intent)
        } else {
            app.startService(intent)
        }
    }

    fun cancel(context: Context, modelId: String) {
        val app = context.applicationContext
        val intent = Intent(app, ModelDownloadService::class.java).apply {
            action = ModelDownloadService.ACTION_CANCEL
            putExtra(ModelDownloadService.EXTRA_MODEL_ID, modelId)
        }
        app.startService(intent)
    }

    fun notifyProgress(modelId: String, received: Long, total: Long) {
        val progress = if (total > 0L) {
            (received.toDouble() / total.toDouble()).coerceIn(0.0, 1.0)
        } else {
            0.0
        }
        emit(
            mapOf(
                "modelId" to modelId,
                "status" to "downloading",
                "progress" to progress,
                "receivedBytes" to received,
                "totalBytes" to total
            )
        )
    }

    fun notifyComplete(modelId: String, total: Long, path: String) {
        emit(
            mapOf(
                "modelId" to modelId,
                "status" to "complete",
                "progress" to 1.0,
                "receivedBytes" to total,
                "totalBytes" to total,
                "path" to path
            )
        )
    }

    fun notifyError(modelId: String, error: String) {
        emit(
            mapOf(
                "modelId" to modelId,
                "status" to "error",
                "error" to error
            )
        )
    }

    fun notifyCancelled(modelId: String) {
        emit(
            mapOf(
                "modelId" to modelId,
                "status" to "cancelled"
            )
        )
        states.remove(modelId)
    }

    fun deleteFile(context: Context, filename: String): Boolean {
        val cleanName = safeFilename(filename)
        val dir = modelsDir(context)
        File(dir, "$cleanName.part").delete()
        val f = File(dir, cleanName)
        return f.exists() && f.delete()
    }
}
