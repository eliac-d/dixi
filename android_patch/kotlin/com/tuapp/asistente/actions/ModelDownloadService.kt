package com.tuapp.asistente.actions

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Environment
import android.os.IBinder
import android.os.PowerManager
import com.tuapp.asistente.MainActivity
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class ModelDownloadService : Service() {

    companion object {
        const val ACTION_START = "com.tuapp.asistente.DOWNLOAD_START"
        const val ACTION_CANCEL = "com.tuapp.asistente.DOWNLOAD_CANCEL"
        const val EXTRA_MODEL_ID = "modelId"
        const val EXTRA_URL = "url"
        const val EXTRA_FILENAME = "filename"
        const val EXTRA_EXPECTED_BYTES = "expectedBytes"
        private const val CHANNEL_ID = "orbit_model_downloads"
        private const val NOTIF_ID = 4102
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val cancelled = ConcurrentHashMap<String, AtomicBoolean>()
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val modelId = intent.getStringExtra(EXTRA_MODEL_ID).orEmpty()
                val url = intent.getStringExtra(EXTRA_URL).orEmpty()
                val filename = intent.getStringExtra(EXTRA_FILENAME).orEmpty()
                val expectedBytes = intent.getLongExtra(EXTRA_EXPECTED_BYTES, 0L)

                if (modelId.isNotEmpty() && url.isNotEmpty() && filename.isNotEmpty()) {
                    startForegroundCompat("Preparando descarga...", 0, true)
                    val flag = AtomicBoolean(false)
                    cancelled[modelId]?.set(true)
                    cancelled[modelId] = flag
                    executor.execute {
                        downloadFile(modelId, url, filename, expectedBytes, flag)
                    }
                }
            }
            ACTION_CANCEL -> {
                val modelId = intent.getStringExtra(EXTRA_MODEL_ID).orEmpty()
                cancelled[modelId]?.set(true)
                ModelDownloader.notifyCancelled(modelId)
                if (ModelDownloader.activeCount() == 0) {
                    stopForegroundCompat()
                    stopSelf()
                }
            }
        }
        return START_NOT_STICKY
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Descarga de modelos",
                NotificationManager.IMPORTANCE_LOW
            )
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildNotification(text: String, progress: Int, indeterminate: Boolean): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pi = PendingIntent.getActivity(
            this,
            0,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle("Orbit · Descargando modelo")
            .setContentText(text)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentIntent(pi)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setProgress(100, progress.coerceIn(0, 100), indeterminate)
            .build()
    }

    private fun startForegroundCompat(text: String, progress: Int, indeterminate: Boolean) {
        val notif = buildNotification(text, progress, indeterminate)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(NOTIF_ID, notif)
        }
    }

    private fun updateNotification(text: String, progress: Int, indeterminate: Boolean) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(NOTIF_ID, buildNotification(text, progress, indeterminate))
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Orbit:ModelDownload").apply {
            acquire(60 * 60 * 1000L)
        }
    }

    private fun releaseWakeLock() {
        runCatching {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        }
        wakeLock = null
    }

    private fun modelsDir(): File {
        val base = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS) ?: filesDir
        return File(base, "models").apply {
            if (!exists()) mkdirs()
        }
    }

    private fun openConnection(urlStr: String, rangeStart: Long): HttpURLConnection {
        var current = urlStr
        for (i in 0 until 6) {
            val conn = (URL(current).openConnection() as HttpURLConnection).apply {
                connectTimeout = 20000
                readTimeout = 30000
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "Orbit/1.0")
                if (rangeStart > 0) {
                    setRequestProperty("Range", "bytes=$rangeStart-")
                }
            }
            val code = conn.responseCode
            if (code == HttpURLConnection.HTTP_MOVED_PERM ||
                code == HttpURLConnection.HTTP_MOVED_TEMP ||
                code == HttpURLConnection.HTTP_SEE_OTHER ||
                code == 307 || code == 308
            ) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrEmpty()) throw IllegalStateException("Redirección sin destino")
                current = URL(URL(current), loc).toString()
                continue
            }
            return conn
        }
        throw IllegalStateException("Demasiadas redirecciones")
    }

    private fun downloadFile(
        modelId: String,
        url: String,
        filename: String,
        expectedBytes: Long,
        cancelFlag: AtomicBoolean
    ) {
        acquireWakeLock()
        var conn: HttpURLConnection? = null
        try {
            val dir = modelsDir()
            val dest = File(dir, filename)
            val part = File(dir, "$filename.part")

            if (dest.exists() && expectedBytes > 0 && dest.length() == expectedBytes) {
                ModelDownloader.notifyComplete(modelId, dest.length(), dest.absolutePath)
                return
            }

            var downloaded = if (part.exists()) part.length() else 0L
            conn = openConnection(url, downloaded)
            val code = conn.responseCode

            if (code == 416) {
                part.delete()
                conn.disconnect()
                downloaded = 0L
                conn = openConnection(url, 0L)
            }

            val finalCode = conn.responseCode
            if (finalCode != HttpURLConnection.HTTP_OK && finalCode != HttpURLConnection.HTTP_PARTIAL) {
                throw IllegalStateException("HTTP $finalCode")
            }

            val append = finalCode == HttpURLConnection.HTTP_PARTIAL && downloaded > 0L
            if (!append) {
                downloaded = 0L
            }

            val contentLen = conn.contentLengthLong
            val total = when {
                append && contentLen > 0 -> downloaded + contentLen
                contentLen > 0 -> contentLen
                else -> expectedBytes
            }

            ModelDownloader.notifyProgress(modelId, downloaded, total)

            val buffer = ByteArray(64 * 1024)
            var lastEmit = 0L

            conn.inputStream.use { input ->
                FileOutputStream(part, append).use { output ->
                    while (!cancelFlag.get()) {
                        val read = input.read(buffer)
                        if (read == -1) break
                        output.write(buffer, 0, read)
                        downloaded += read

                        val now = System.currentTimeMillis()
                        if (now - lastEmit >= 350L) {
                            lastEmit = now
                            ModelDownloader.notifyProgress(modelId, downloaded, total)
                            val pct = if (total > 0L) ((downloaded * 100) / total).toInt() else 0
                            val mbDone = downloaded / (1024 * 1024)
                            val mbTotal = total / (1024 * 1024)
                            val label = if (total > 0L) {
                                "$filename · $pct% ($mbDone/$mbTotal MB)"
                            } else {
                                "$filename · $mbDone MB"
                            }
                            updateNotification(label, pct, total <= 0L)
                        }
                    }
                }
            }

            if (cancelFlag.get()) {
                part.delete()
                ModelDownloader.notifyCancelled(modelId)
                return
            }

            if (dest.exists()) dest.delete()
            if (!part.renameTo(dest)) {
                throw IllegalStateException("No se pudo guardar el archivo final")
            }

            ModelDownloader.notifyComplete(modelId, dest.length(), dest.absolutePath)
        } catch (e: Exception) {
            if (cancelFlag.get()) {
                ModelDownloader.notifyCancelled(modelId)
            } else {
                ModelDownloader.notifyError(modelId, e.message ?: "Error de descarga")
            }
        } finally {
            runCatching { conn?.disconnect() }
            cancelled.remove(modelId)
            releaseWakeLock()
            if (ModelDownloader.activeCount() == 0) {
                stopForegroundCompat()
                stopSelf()
            }
        }
    }

    override fun onDestroy() {
        releaseWakeLock()
        executor.shutdownNow()
        super.onDestroy()
    }
}
