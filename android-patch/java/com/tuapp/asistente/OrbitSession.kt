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
import android.speech.tts.TextToSpeech
import android.service.voice.VoiceInteractionSession
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.platform.ComposeView
import org.json.JSONObject
import java.util.ArrayList
import java.util.Locale

class OrbitSession(context: Context) : VoiceInteractionSession(context) {

    private val mainHandler = Handler(Looper.getMainLooper())
    private var speechRecognizer: SpeechRecognizer? = null
    private var tts: TextToSpeech? = null
    private val currentState = mutableStateOf("idle")

    override fun onCreateContentView(): View {
        val rootLayout = FrameLayout(context)
        rootLayout.setBackgroundColor(Color.TRANSPARENT)
        rootLayout.fitsSystemWindows = true

        val composeView = ComposeView(context)
        composeView.setContent {
            OrbView(state = currentState.value)
        }

        rootLayout.addView(composeView)

        if (SpeechRecognizer.isRecognitionAvailable(context)) {
            speechRecognizer = SpeechRecognizer.createSpeechRecognizer(context)
            setupSpeechRecognizer()
        }

        tts = TextToSpeech(context) { status ->
            if (status == TextToSpeech.SUCCESS) {
                tts?.language = Locale("es", "ES")
            }
        }

        return rootLayout
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        val lp = window.attributes
        lp.gravity = Gravity.BOTTOM
        lp.width = WindowManager.LayoutParams.MATCH_PARENT
        lp.height = WindowManager.LayoutParams.WRAP_CONTENT
        lp.dimAmount = 0.4f
        lp.flags = WindowManager.LayoutParams.FLAG_DIM_BEHIND
        window.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        window.attributes = lp

        startListening()
    }

    override fun onHide() {
        super.onHide()
        stopEverything()
    }

    override fun onDestroy() {
        stopEverything()
        speechRecognizer?.destroy()
        speechRecognizer = null
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }

    private fun stopEverything() {
        speechRecognizer?.cancel()
        tts?.stop()
    }

    private fun startListening() {
        if (speechRecognizer == null) return
        if (context.checkCallingOrSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) return

        tts?.stop()
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "es-ES")
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        }
        speechRecognizer?.cancel()
        speechRecognizer?.startListening(intent)
    }

    private fun setupSpeechRecognizer() {
        speechRecognizer?.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) {
                currentState.value = "listening"
            }
            override fun onBeginningOfSpeech() {}
            override fun onRmsChanged(rmsdB: Float) {}
            override fun onBufferReceived(buffer: ByteArray?) {}
            override fun onEndOfSpeech() {
                currentState.value = "thinking"
            }
            override fun onError(error: Int) {
                currentState.value = "idle"
            }
            override fun onResults(results: Bundle?) {
                val matches = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                if (!matches.isNullOrEmpty()) {
                    speakResponse(matches[0])
                } else {
                    currentState.value = "idle"
                }
            }
            override fun onPartialResults(partialResults: Bundle?) {}
            override fun onEvent(eventType: Int, params: Bundle?) {}
        })
    }

    private fun speakResponse(text: String) {
        currentState.value = "speaking"
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "orbit")
        tts?.setOnUtteranceProgressListener(object : android.speech.tts.UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {}
            override fun onDone(utteranceId: String?) {
                currentState.value = "idle"
                startListening()
            }
            override fun onError(utteranceId: String?) {
                currentState.value = "idle"
            }
        })
    }
}