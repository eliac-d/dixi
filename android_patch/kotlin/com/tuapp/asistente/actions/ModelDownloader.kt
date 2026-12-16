package com.tuapp.asistente.actions

import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import io.flutter.plugin.common.EventChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap

object ModelDownloader : EventChannel.StreamHandler {

    private var sink: EventChannel.EventSink? = null
    private val active = ConcurrentHashMap<String, Long>()
    private val handler = Handler(Looper.getMainLooper())
    private val pollers = ConcurrentHashMap<String, Runnable>()

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun emit(map: Map<String, Any?>) {
        handler.post { sink?.success(map) }
    }
 
    fun start(context: Context, modelId: String, url: String, filename: String, expectedBytes: Long) {
        val app = context.applicationContext
        val dir = File(app.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "models")
        if (!dir.exists()) dir.mkdirs()

        val dest = File(dir, filename)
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

        val dm = app.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager

        val req = DownloadManager.Request(Uri.parse(url))
            .setTitle("Orbit · Descargando modelo")
            .setDescription(filename)
            .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
            .setAllowedOverMetered(true)
            .setAllowedOverRoaming(false)
            .setDestinationInExternalFilesDir(app, Environment.DIRECTORY_DOWNLOADS, "models/$filename")

        val dlId: Long
        try {
            dlId = dm.enqueue(req)
        } catch (e: Exception) {
            emit(
                mapOf(
                    "modelId" to modelId,
                    "status" to "error",
                    "error" to (e.message ?: "No se pudo iniciar la descarga")
                )
            )
            return
        }

        active[modelId] = dlId

        emit(
            mapOf(
                "modelId" to modelId,
                "status" to "downloading",
                "progress" to 0.0,
                "receivedBytes" to 0,
                "totalBytes" to expectedBytes
            )
        )

        startPolling(app, modelId, dlId, filename, expectedBytes)
    }

    private fun startPolling(
        context: Context,
        modelId: String,
        dlId: Long,
        filename: String,
        expectedBytes: Long
    ) {
        val dm = context.getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        val runnable = object : Runnable {
            override fun run() {
                val cursor = dm.query(DownloadManager.Query().setFilterById(dlId))
                if (cursor == null) return
                try {
                    if (cursor.moveToFirst()) {
                        val received = cursor.getLong(
                            cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)
                        )
                        val total = cursor.getLong(
                            cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_BYTES)
                        ).let { if (it > 0) it else expectedBytes }
                        val status = cursor.getInt(
                            cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS)
                        )
                        val reason = cursor.getInt(
                            cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON)
                        )

                        val progress = if (total > 0) received.toDouble() / total.toDouble() else 0.0

                        when (status) {
                            DownloadManager.STATUS_RUNNING, DownloadManager.STATUS_PENDING -> {
                                emit(
                                    mapOf(
                                        "modelId" to modelId,
                                        "status" to "downloading",
                                        "progress" to progress,
                                        "receivedBytes" to received,
                                        "totalBytes" to total
                                    )
                                )
                                handler.postDelayed(this, 350)
                            }
                            DownloadManager.STATUS_PAUSED -> {
                                emit(
                                    mapOf(
                                        "modelId" to modelId,
                                        "status" to "paused",
                                        "progress" to progress,
                                        "receivedBytes" to received,
                                        "totalBytes" to total
                                    )
                                )
                                handler.postDelayed(this, 1000)
                            }
                            DownloadManager.STATUS_SUCCESSFUL -> {
                                val path = File(
                                    File(context.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "models"),
                                    filename
                                ).absolutePath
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
                                active.remove(modelId)
                                pollers.remove(modelId)
                            }
                            DownloadManager.STATUS_FAILED -> {
                                emit(
                                    mapOf(
                                        "modelId" to modelId,
                                        "status" to "error",
                                        "error" to "Descarga fallida (código $reason)"
                                    )
                                )
                                active.remove(modelId)
                                pollers.remove(modelId)
                            }
                        }
                    } else {
                        handler.postDelayed(this, 500)
                    }
                } finally {
                    cursor.close()
                }
            }
        }
        pollers[modelId] = runnable
        handler.post(runnable)
    }

    fun cancel(context: Context, modelId: String) {
        val dlId = active.remove(modelId) ?: return
        pollers.remove(modelId)?.let { handler.removeCallbacks(it) }
        val dm = context.applicationContext
            .getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        dm.remove(dlId)
        emit(mapOf("modelId" to modelId, "status" to "cancelled"))
    }

    fun deleteFile(context: Context, filename: String): Boolean {
        val dir = File(context.applicationContext.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS), "models")
        val f = File(dir, filename)
        return f.exists() && f.delete()
    }
}
