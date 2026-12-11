package com.tuapp.asistente

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.service.voice.VoiceInteractionSession
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MySession(context: Context) : VoiceInteractionSession(context) {
    private var flutterEngine: FlutterEngine? = null
    private var flutterView: FlutterView? = null
    private var channel: MethodChannel? = null
    private var speechRecognizer: SpeechRecognizer? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreateContentView(): View {
        val app = context.applicationContext as MainApplication
        val options = FlutterEngineGroup.Options(context)
            .setInitialRoute("/assistant")
        val engine = app.flutterEngineGroup.createAndRunEngine(options)
        flutterEngine = engine

        val methodChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "orbit/assistant")
        channel = methodChannel

        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "close" -> {
                    stopNativeListening()
                    hide()
                    result.success(null)
                }
                "openApp" -> {
                    stopNativeListening()
                    val intent = Intent(context, MainActivity::class.java).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    context.startActivity(intent)
                    hide()
                    result.success(null)
                }
                "startListening" -> {
                    startNativeListening(result)
                }
                "stopListening" -> {
                    stopNativeListening()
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

    private fun startNativeListening(result: MethodChannel.Result) {
        val granted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED

        if (!granted) {
            result.success(false)
            return
        }

        if (!SpeechRecognizer.isRecognitionAvailable(context)) {
            result.success(false)
            return
        }

        mainHandler.post {
            try {
                speechRecognizer?.destroy()
                val recognizer = SpeechRecognizer.createSpeechRecognizer(context)
                speechRecognizer = recognizer

                recognizer.setRecognitionListener(object : RecognitionListener {
                    override fun onReadyForSpeech(params: Bundle?) {}
                    override fun onBeginningOfSpeech() {}
                    override fun onRmsChanged(rmsdB: Float) {}
                    override fun onBufferReceived(buffer: ByteArray?) {}
                    override fun onEndOfSpeech() {}

                    override fun onError(error: Int) {
                        channel?.invokeMethod("onSpeechStop", null)
                    }

                    override fun onResults(results: Bundle?) {
                        val list = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = list?.firstOrNull() ?: ""
                        channel?.invokeMethod(
                            "onSpeechResult",
                            mapOf("text" to text, "done" to true)
                        )
                    }

                    override fun onPartialResults(partialResults: Bundle?) {
                        val list = partialResults?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        val text = list?.firstOrNull() ?: ""
                        if (text.isNotEmpty()) {
                            channel?.invokeMethod(
                                "onSpeechResult",
                                mapOf("text" to text, "done" to false)
                            )
                        }
                    }

                    override fun onEvent(eventType: Int, params: Bundle?) {}
                })

                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(
                        RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                        RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                    )
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, Locale.getDefault().toLanguageTag())
                    putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                }

                recognizer.startListening(intent)
                result.success(true)
            } catch (_: Exception) {
                result.success(false)
            }
        }
    }

    private fun stopNativeListening() {
        mainHandler.post {
            try {
                speechRecognizer?.stopListening()
            } catch (_: Exception) {}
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
        stopNativeListening()
        flutterEngine?.lifecycleChannel?.appIsPaused()
    }

    override fun onDestroy() {
        mainHandler.post {
            speechRecognizer?.destroy()
            speechRecognizer = null
        }
        flutterView?.detachFromFlutterEngine()
        flutterView = null
        flutterEngine?.destroy()
        flutterEngine = null
        super.onDestroy()
    }
}
