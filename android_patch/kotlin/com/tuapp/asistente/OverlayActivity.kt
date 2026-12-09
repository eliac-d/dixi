package com.tuapp.asistente

import android.os.Bundle
import androidx.fragment.app.FragmentActivity
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.engine.FlutterEngine

class OverlayActivity : FragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setTheme(android.R.style.Theme_Translucent_NoTitleBar_Fullscreen)
        
        val app = application as MainApplication
        val fragment = FlutterFragment.withEngine(app.overlayEngine)
            .transparencyMode(FlutterFragment.TransparencyMode.transparent)
            .build()
        
        supportFragmentManager.beginTransaction()
            .replace(android.R.id.content, fragment)
            .commit()
    }
}