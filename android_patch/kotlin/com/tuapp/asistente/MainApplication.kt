package com.tuapp.asistente

import android.app.Application
import io.flutter.embedding.engine.FlutterEngineGroup

class MainApplication : Application() {
    lateinit var flutterEngineGroup: FlutterEngineGroup

    override fun onCreate() {
        super.onCreate()
        flutterEngineGroup = FlutterEngineGroup(this)
    }
}