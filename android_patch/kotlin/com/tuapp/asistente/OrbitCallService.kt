package com.tuapp.asistente

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

object CallBridge {
    private var channel: MethodChannel? = null

    fun register(context: Context, flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val methodChannel = MethodChannel(messenger, "orbit/call")
        channel = methodChannel

        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startCall" -> {
                    val intent = Intent(context, OrbitCallService::class.java).apply {
                        action = OrbitCallService.ACTION_START
                    }
                    context.startForegroundService(intent)
                    result.success(true)
                }
                "updateStatus" -> {
                    val text = call.argument<String>("text") ?: "En llamada"
                    val intent = Intent(context, OrbitCallService::class.java).apply {
                        action = OrbitCallService.ACTION_UPDATE
                        putExtra(OrbitCallService.EXTRA_STATUS, text)
                    }
                    context.startService(intent)
                    result.success(true)
                }
                "endCall" -> {
                    val intent = Intent(context, OrbitCallService::class.java).apply {
                        action = OrbitCallService.ACTION_STOP
                    }
                    context.startService(intent)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun notifyHangUp() {
        Handler(Looper.getMainLooper()).post {
            channel?.invokeMethod("onHangUp", null)
        }
    }
}

class OrbitCallService : Service() {
    companion object {
        const val CHANNEL_ID = "orbit_call_channel"
        const val NOTIFICATION_ID = 9042
        const val ACTION_START = "com.tuapp.asistente.CALL_START"
        const val ACTION_UPDATE = "com.tuapp.asistente.CALL_UPDATE"
        const val ACTION_STOP = "com.tuapp.asistente.CALL_STOP"
        const val ACTION_HANG_UP = "com.tuapp.asistente.CALL_HANG_UP"
        const val EXTRA_STATUS = "status_text"
    }

    private var callStartMillis: Long = 0L
    private var currentStatus: String = "En llamada"

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                callStartMillis = System.currentTimeMillis()
                currentStatus = "Escuchando..."
                val notification = buildNotification(currentStatus)
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                )
            }
            ACTION_UPDATE -> {
                if (callStartMillis > 0L) {
                    currentStatus = intent.getStringExtra(EXTRA_STATUS) ?: currentStatus
                    val manager = getSystemService(NotificationManager::class.java)
                    manager.notify(NOTIFICATION_ID, buildNotification(currentStatus))
                }
            }
            ACTION_HANG_UP -> {
                CallBridge.notifyHangUp()
                stopCallService()
            }
            ACTION_STOP -> {
                stopCallService()
            }
        }
        return START_NOT_STICKY
    }

    private fun stopCallService() {
        callStartMillis = 0L
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun createChannel() {
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Llamada con Orbit",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(statusText: String): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val openPendingIntent = PendingIntent.getActivity(
            this,
            101,
            openIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val hangUpIntent = Intent(this, OrbitCallService::class.java).apply {
            action = ACTION_HANG_UP
        }
        val hangUpPendingIntent = PendingIntent.getService(
            this,
            102,
            hangUpIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val iconRes = applicationInfo.icon.takeIf { it != 0 }
            ?: android.R.drawable.ic_btn_speak_now

        val builder = Notification.Builder(this, CHANNEL_ID)
            .setSmallIcon(iconRes)
            .setContentIntent(openPendingIntent)
            .setOngoing(true)
            .setUsesChronometer(true)
            .setWhen(if (callStartMillis > 0L) callStartMillis else System.currentTimeMillis())

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val caller = Person.Builder()
                .setName("Orbit")
                .setImportant(true)
                .build()
            builder.setStyle(Notification.CallStyle.forOngoingCall(caller, hangUpPendingIntent))
        } else {
            val hangUpAction = Notification.Action.Builder(
                null,
                "Colgar",
                hangUpPendingIntent
            ).build()
            builder
                .setContentTitle("Orbit")
                .setContentText(statusText)
                .setCategory(Notification.CATEGORY_CALL)
                .addAction(hangUpAction)
        }

        return builder.build()
    }
}
