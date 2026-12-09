package com.tuapp.asistente

import android.content.Context
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup

class OverlayActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? {
        val app = application as MainApplication
        val options = FlutterEngineGroup.Options(context)
            .setInitialRoute("/overlay")
        return app.flutterEngineGroup.createAndRunEngine(options)
    }
}