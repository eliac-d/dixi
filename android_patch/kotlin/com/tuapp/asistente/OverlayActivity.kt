package com.tuapp.asistente

import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.view.WindowManager
import androidx.fragment.app.FragmentActivity
import io.flutter.embedding.android.FlutterFragment

class OverlayActivity : FragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        
        window.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        window.setFlags(WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS, WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS)
        setTheme(android.R.style.Theme_Translucent_NoTitleBar_Fullscreen)
        
        val fragment: FlutterFragment = FlutterFragment.withNewEngine()
            .initialRoute("/overlay")
            .build()
            
        supportFragmentManager.beginTransaction()
            .replace(android.R.id.content, fragment)
            .commit()
    }
}