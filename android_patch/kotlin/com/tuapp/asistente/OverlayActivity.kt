package com.tuapp.asistente

import android.os.Bundle
import android.view.WindowManager
import androidx.fragment.app.FragmentActivity
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterView

class OverlayActivity : FragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setTheme(android.R.style.Theme_Translucent_NoTitleBar_Fullscreen)
        window.setFlags(WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS, WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS)
        
        val fragment = FlutterFragment.withNewEngine()
            .initialRoute("/overlay")
            .backgroundMode(FlutterView.BackgroundMode.transparent)
            .build()
        
        supportFragmentManager.beginTransaction()
            .replace(android.R.id.content, fragment)
            .commit()
    }
}