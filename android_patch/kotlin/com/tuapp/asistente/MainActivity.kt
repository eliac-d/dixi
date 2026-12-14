package com.tuapp.asistente

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        OrbitBridge.register(this, flutterEngine)
        CallBridge.register(this, flutterEngine)
        CallAudioRecorder.register(flutterEngine.dartExecutor.binaryMessenger, cacheDir)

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
