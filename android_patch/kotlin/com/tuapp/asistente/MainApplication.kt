package com.tuapp.asistente

import android.app.Application
import com.tuapp.asistente.actions.LlamaBridge
import com.tuapp.asistente.actions.WhisperBridge
import io.flutter.embedding.engine.FlutterEngineGroup

class MainApplication : Application() {
    lateinit var flutterEngineGroup: FlutterEngineGroup
    val llamaBridge: LlamaBridge by lazy { LlamaBridge() }
    val whisperBridge: WhisperBridge by lazy { WhisperBridge() }

    override fun onCreate() {
        super.onCreate()
        flutterEngineGroup = FlutterEngineGroup(this)
    }
}
