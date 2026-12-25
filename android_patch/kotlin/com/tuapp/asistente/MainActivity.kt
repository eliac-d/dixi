package com.tuapp.asistente

import com.tuapp.asistente.actions.HardwareActions
import com.tuapp.asistente.actions.ModelDownloader
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        OrbitBridge.register(this, flutterEngine)
        CallBridge.register(this, flutterEngine)
        CallAudioRecorder.register(flutterEngine.dartExecutor.binaryMessenger, cacheDir)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "orbit/hardware").setMethodCallHandler { call, result ->
            when (call.method) {
                "getInfo" -> result.success(HardwareActions.getHardwareInfo(this))
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "orbit/download").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val id = call.argument<String>("modelId").orEmpty()
                    val url = call.argument<String>("url").orEmpty()
                    val filename = call.argument<String>("filename").orEmpty()
                    val expected = call.argument<Number>("expectedBytes")?.toLong() ?: 0L
                    if (id.isEmpty() || url.isEmpty() || filename.isEmpty()) {
                        result.error("BAD_ARGS", "modelId, url y filename son obligatorios", null)
                    } else {
                        ModelDownloader.start(this, id, url, filename, expected)
                        result.success(true)
                    }
                }
                "cancel" -> {
                    val id = call.argument<String>("modelId").orEmpty()
                    ModelDownloader.cancel(this, id)
                    result.success(true)
                }
                "activeDownloads" -> {
                    result.success(ModelDownloader.getStates())
                }
                "deleteFile" -> {
                    val filename = call.argument<String>("filename").orEmpty()
                    result.success(ModelDownloader.deleteFile(this, filename))
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, "orbit/download_events").setStreamHandler(ModelDownloader)

        val app = application as MainApplication
        MethodChannel(messenger, "orbit/llm").setMethodCallHandler(app.llamaBridge)
        EventChannel(messenger, "orbit/llm_events").setStreamHandler(app.llamaBridge)

        MethodChannel(messenger, "orbit/whisper").setMethodCallHandler(app.whisperBridge)
        EventChannel(messenger, "orbit/whisper_events").setStreamHandler(app.whisperBridge)
    }

    override fun onResume() {
        super.onResume()
        CallBridge.onAppResume(this)
    }

    override fun onPause() {
        CallBridge.onAppPause(this)
        super.onPause()
    }
}
