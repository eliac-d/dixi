
package com.tuapp.asistente

import android.app.Application
import com.tuapp.asistente.actions.LlamaBridge
import io.flutter.embedding.engine.FlutterEngineGroup

class MainApplication : Application() {
    lateinit var flutterEngineGroup: FlutterEngineGroup
    val llamaBridge: LlamaBridge by lazy { LlamaBridge() }

    override fun onCreate() {
        super.onCreate()
        flutterEngineGroup = FlutterEngineGroup(this)
    }
}