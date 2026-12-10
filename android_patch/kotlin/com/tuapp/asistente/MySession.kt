package com.tuapp.asistente

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.service.voice.VoiceInteractionSession
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.plugin.common.MethodChannel

class MySession(context: Context) : VoiceInteractionSession(context) {
    private var flutterEngine: FlutterEngine? = null
    private var flutterView: FlutterView? = null

    override fun onCreateContentView(): View {
        val app = context.applicationContext as MainApplication
        val options = FlutterEngineGroup.Options(context)
            .setInitialRoute("/assistant")
        val engine = app.flutterEngineGroup.createAndRunEngine(options)
        flutterEngine = engine

        MethodChannel(engine.dartExecutor.binaryMessenger, "orbit/assistant")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "close" -> {
                        hide()
                        result.success(null)
                    }
                    "openApp" -> {
                        val intent = Intent(context, MainActivity::class.java).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        context.startActivity(intent)
                        hide()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        val textureView = FlutterTextureView(context).apply {
            isOpaque = false
        }

        flutterView = FlutterView(context, textureView).apply {
            setBackgroundColor(Color.TRANSPARENT)
            attachToFlutterEngine(engine)
        }

        return FrameLayout(context).apply {
            setBackgroundColor(Color.TRANSPARENT)
            addView(
                flutterView,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.MATCH_PARENT
                )
            )
        }
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        window?.window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        }
        flutterEngine?.lifecycleChannel?.appIsResumed()
    }

    override fun onHide() {
        super.onHide()
        flutterEngine?.lifecycleChannel?.appIsPaused()
    }

    override fun onDestroy() {
        flutterView?.detachFromFlutterEngine()
        flutterView = null
        flutterEngine?.destroy()
        flutterEngine = null
        super.onDestroy()
    }
}
