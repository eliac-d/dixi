package com.tuapp.asistente

import android.content.Context
import android.graphics.Color
import android.os.Bundle
import android.service.voice.VoiceInteractionSession
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngineGroup

class MySession(context: Context) : VoiceInteractionSession(context) {
    private var flutterView: FlutterView? = null

    override fun onCreateContentView(): android.view.View {
        val app = context.applicationContext as MainApplication
        val options = FlutterEngineGroup.Options(context)
            .setInitialRoute("/overlay")
        val engine = app.flutterEngineGroup.createAndRunEngine(options)
        
        flutterView = FlutterView(context).apply {
            setBackgroundColor(Color.TRANSPARENT)
            attachToFlutterEngine(engine)
        }
        return flutterView!!
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
    }

    override fun onHide() {
        super.onHide()
        flutterView?.detachFromFlutterEngine()
        flutterView = null
    }
}