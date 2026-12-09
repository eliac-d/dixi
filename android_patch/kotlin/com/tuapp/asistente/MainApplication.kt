package com.tuapp.asistente

import android.app.Application
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup

class MainApplication : Application() {
    lateinit var flutterEngineGroup: FlutterEngineGroup
    lateinit var mainEngine: FlutterEngine
    lateinit var overlayEngine: FlutterEngine

    override fun onCreate() {
        super.onCreate()
        flutterEngineGroup = FlutterEngineGroup(this)
        mainEngine = flutterEngineGroup.createAndRunEngine(this, "main")
        overlayEngine = flutterEngineGroup.createAndRunEngine(this, "overlay")
    }
}