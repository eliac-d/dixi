package com.tuapp.asistente

import android.app.assist.AssistStructure
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.voice.VoiceInteractionSession
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.util.Log
import android.view.WindowManager
import com.tuapp.asistente.actions.AppActions
import com.tuapp.asistente.actions.CommsActions
import com.tuapp.asistente.actions.HardwareActions
import com.tuapp.asistente.actions.MediaActions
import com.tuapp.asistente.actions.SystemActions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

object AssistBridge {
    @Volatile var screenContext: String = ""
    private var activeSessionRef: WeakReference<MySession>? = null
    private var listenerRef: WeakReference<((String) -> Unit)>? = null

    fun attachSession(session: MySession) {
        activeSessionRef = WeakReference(session)
    }

    fun attachListener(listener: (String) -> Unit) {
        listenerRef = WeakReference(listener)
        val current = screenContext
        if (current.isNotEmpty()) listener(current)
    }

    fun detachListener() {
        listenerRef = null
    }

    fun updateScreenContext(text: String) {
        screenContext = text
        listenerRef?.get()?.invoke(text)
    }

    fun finishSession() {
        screenContext = ""
        activeSessionRef?.get()?.let {
            runCatching { it.finish() }
        }
        activeSessionRef = null
    }
}

object OrbitBridge {
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private val pendingCallbacks = mutableListOf<() -> Unit>()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val pendingResults = mutableMapOf<String, MethodChannel.Result>()
    private var utteranceCounter = 0L

    private val maleNames = listOf("Mateo", "Diego", "Álvaro", "Santiago", "Lucas", "Daniel")
    private val femaleNames = listOf("Sofía", "Valeria", "Lucía", "Camila", "Elvira", "Paula")

    private fun resolveVoiceLabel(v: Voice, index: Int): String {
        val raw = v.name.lowercase(Locale.ROOT)
        val features = v.features?.joinToString(" ")?.lowercase(Locale.ROOT).orEmpty()
        val country = v.locale.country.uppercase(Locale.ROOT).ifEmpty { "ES" }
        val base = when {
            raw.contains("x-eed") -> "Álvaro"
            raw.contains("x-eef") -> "Diego"
            raw.contains("x-eea") -> "Lucía"
            raw.contains("x-eec") -> "Elvira"
            raw.contains("x-eee") -> "Paula"
            raw.contains("x-esd") -> "Mateo"
            raw.contains("x-esf") -> "Santiago"
            raw.contains("x-sfd") || raw.contains("x-sfg") -> "Lucas"
            raw.contains("x-esc") -> "Camila"
            raw.contains("x-sfb") -> "Valeria"
            raw.contains("es-us-language") -> "Sofía"
            raw.contains("es-es-language") -> "Elena"
            features.contains("female") || (raw.contains("female") && !raw.contains("male_")) ->
                femaleNames[index % femaleNames.size]
            features.contains("male") || raw.contains("male") ->
                maleNames[index % maleNames.size]
            else -> "Voz ${index + 1}"
        }
        return "$base ($country)"
    }

    private fun clearPendingResults(value: Boolean) {
        val copy = pendingResults.values.toList()
        pendingResults.clear()
        copy.forEach { runCatching { it.success(value) } }
    }

    private fun ensureTts(context: Context, onReady: () -> Unit) {
        val current = tts
        if (current != null && ttsReady) {
            onReady()
            return
        }
        pendingCallbacks.add(onReady)
        if (current == null) {
            val initListener = TextToSpeech.OnInitListener { status ->
                ttsReady = (status == TextToSpeech.SUCCESS)
                tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) {}
                    override fun onDone(utteranceId: String?) {
                        mainHandler.post {
                            if (utteranceId != null) {
                                pendingResults.remove(utteranceId)?.let {
                                    runCatching { it.success(true) }
                                }
                            } else {
                                clearPendingResults(true)
                            }
                        }
                    }
                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) {
                        mainHandler.post {
                            if (utteranceId != null) {
                                pendingResults.remove(utteranceId)?.let {
                                    runCatching { it.success(false) }
                                }
                            } else {
                                clearPendingResults(false)
                            }
                        }
                    }
                })
                val callbacks = pendingCallbacks.toList()
                pendingCallbacks.clear()
                callbacks.forEach { it() }
            }
            tts = runCatching {
                TextToSpeech(context.applicationContext, initListener, "com.google.android.tts")
            }.getOrElse {
                TextToSpeech(context.applicationContext, initListener)
            }
        }
    }

    fun register(context: Context, flutterEngine: FlutterEngine) {
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "orbit/tts").setMethodCallHandler { call, result ->
            when (call.method) {
                "getVoices" -> {
                    ensureTts(context) {
                        if (!ttsReady) {
                            Log.e("OrbitTTS", "TTS no inicializado")
                            result.success(emptyList<Any>())
                            return@ensureTts
                        }
                        val allVoices = tts?.voices.orEmpty().toList()
                        val spanish = allVoices.filter {
                            it.locale.language.equals("es", ignoreCase = true)
                        }
                        val source = if (spanish.isNotEmpty()) spanish else allVoices
                        val sorted = source.sortedBy { it.isNetworkConnectionRequired }
                        val list = sorted.mapIndexed { idx, v ->
                            val label = resolveVoiceLabel(v, idx)
                            mapOf(
                                "id" to v.name,
                                "name" to label,
                                "locale" to v.locale.toLanguageTag()
                            )
                        }
                        result.success(list)
                    }
                }
                "speak" -> {
                    val text = call.argument<String>("text")?.trim().orEmpty()
                    val voiceId = call.argument<String>("voice")?.trim().orEmpty()
                    val queue = call.argument<Boolean>("queue") ?: false
                    if (text.isEmpty()) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    ensureTts(context) {
                        val engine = tts
                        if (!ttsReady || engine == null) {
                            result.success(false)
                            return@ensureTts
                        }
                        if (!queue) {
                            clearPendingResults(false)
                        }
                        if (voiceId.isNotEmpty()) {
                            engine.voices?.firstOrNull { it.name == voiceId }?.let {
                                engine.voice = it
                            }
                        } else {
                            engine.language = Locale("es", "ES")
                        }
                        utteranceCounter += 1L
                        val utteranceId = "orbit_tts_$utteranceCounter"
                        pendingResults[utteranceId] = result
                        val mode = if (queue) TextToSpeech.QUEUE_ADD else TextToSpeech.QUEUE_FLUSH
                        val status = engine.speak(text, mode, null, utteranceId)
                        if (status == TextToSpeech.ERROR) {
                            pendingResults.remove(utteranceId)?.let {
                                runCatching { it.success(false) }
                            }
                        }
                    }
                }
                "stop" -> {
                    runCatching { tts?.stop() }
                    clearPendingResults(false)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "orbit/actions").setMethodCallHandler { call, result ->
            when (call.method) {
                "flashlight" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    result.success(SystemActions.setFlashlight(context, enabled))
                }
                "openApp" -> {
                    val app = call.argument<String>("app") ?: call.argument<String>("name") ?: ""
                    result.success(AppActions.openApp(context, app))
                }
                "openSettings" -> {
                    val section = call.argument<String>("section") ?: call.argument<String>("target") ?: ""
                    result.success(AppActions.openSettings(context, section))
                }
                "mediaControl" -> {
                    val action = call.argument<String>("action") ?: "toggle"
                    result.success(MediaActions.mediaControl(context, action))
                }
                "playMusic" -> {
                    val query = call.argument<String>("query") ?: ""
                    result.success(MediaActions.playMusic(context, query))
                }
                "openYouTube" -> {
                    val query = call.argument<String>("query") ?: ""
                    result.success(MediaActions.openYouTube(context, query))
                }
                "setVolume" -> {
                    val direction = call.argument<String>("direction")
                    val level = call.argument<Int>("level")
                    result.success(SystemActions.setVolume(context, direction, level))
                }
                "setAlarm" -> {
                    val hour = call.argument<Int>("hour") ?: 7
                    val minute = call.argument<Int>("minute") ?: 0
                    val label = call.argument<String>("label") ?: "Orbit"
                    result.success(SystemActions.setAlarm(context, hour, minute, label))
                }
                "setTimer" -> {
                    val seconds = call.argument<Int>("seconds") ?: 0
                    val label = call.argument<String>("label") ?: "Orbit"
                    result.success(SystemActions.setTimer(context, seconds, label))
                }
                "openCalendar" -> {
                    result.success(SystemActions.openCalendar(context))
                }
                "dialPhone" -> {
                    val number = call.argument<String>("number") ?: ""
                    result.success(CommsActions.dialPhone(context, number))
                }
                "callPhoneDirect" -> {
                    val number = call.argument<String>("number") ?: ""
                    result.success(CommsActions.callPhoneDirect(context, number))
                }
                "takePhoto" -> {
                    val lens = call.argument<String>("lens") ?: "back"
                    val flash = call.argument<Boolean>("flash") ?: false
                    result.success(SystemActions.takePhoto(context, lens, flash))
                }
                "takePhotoWithPath" -> {
                    val lens = call.argument<String>("lens") ?: "back"
                    val flash = call.argument<Boolean>("flash") ?: false
                    val replied = AtomicBoolean(false)
                    val handler = Handler(Looper.getMainLooper())
                    SystemActions.takePhotoForPath(context, lens, flash) { path ->
                        if (replied.compareAndSet(false, true)) {
                            handler.post { result.success(path) }
                        }
                    }
                }
                "toggleWifi" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    result.success(SystemActions.toggleWifi(context, enabled))
                }
                "toggleBluetooth" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    result.success(SystemActions.toggleBluetooth(context, enabled))
                }
                "toggleAirplane" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    result.success(SystemActions.toggleAirplane(context, enabled))
                }
                "setBrightness" -> {
                    val direction = call.argument<String>("direction")
                    val level = call.argument<Int>("level")
                    result.success(SystemActions.setBrightness(context, direction, level))
                }
                "getBattery" -> {
                    result.success(SystemActions.getBattery(context))
                }
                "openWhatsApp" -> {
                    val phone = call.argument<String>("phone") ?: ""
                    val text = call.argument<String>("text") ?: ""
                    result.success(CommsActions.openWhatsApp(context, phone, text))
                }
                "openMaps" -> {
                    val query = call.argument<String>("query") ?: ""
                    result.success(CommsActions.openMaps(context, query))
                }
                "openUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    result.success(CommsActions.openUrl(context, url))
                }
                else -> result.notImplemented()
            }
        }
    }
}

class MySession(context: Context) : VoiceInteractionSession(context) {

    companion object {
        private const val MAX_SCREEN_CHARS = 1600
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()

    override fun onPrepareShow(args: Bundle?, showFlags: Int) {
        super.onPrepareShow(args, showFlags)
        setUiEnabled(false)
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        AssistBridge.attachSession(this)
        AssistBridge.updateScreenContext("")

        val intent = Intent(context, OrbitAssistActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }

        val launched = if (Build.VERSION.SDK_INT >= 34) {
            runCatching {
                VoiceInteractionSession::class.java
                    .getMethod("startAssistantActivity", Intent::class.java)
                    .invoke(this, intent)
                true
            }.getOrDefault(false)
        } else false

        if (!launched) {
            context.startActivity(intent)
        }
    }

    override fun onHandleAssist(state: AssistState) {
        super.onHandleAssist(state)
        val structure = state.assistStructure ?: return
        worker.execute {
            val sb = StringBuilder()
            for (i in 0 until structure.windowNodeCount) {
                extractNodeText(structure.getWindowNodeAt(i).rootViewNode, sb, 0)
                if (sb.length >= MAX_SCREEN_CHARS) break
            }
            val captured = sb.toString().trim()
            val clipped = if (captured.length > MAX_SCREEN_CHARS) {
                captured.substring(0, MAX_SCREEN_CHARS)
            } else captured
            mainHandler.post {
                AssistBridge.updateScreenContext(clipped)
            }
        }
    }

    private fun extractNodeText(node: AssistStructure.ViewNode?, sb: StringBuilder, depth: Int) {
        if (node == null || depth > 18 || sb.length >= MAX_SCREEN_CHARS) return
        val txt = node.text?.toString()?.trim()
        if (!txt.isNullOrEmpty()) {
            if (sb.isNotEmpty()) sb.append('\n')
            sb.append(txt)
        }
        for (i in 0 until node.childCount) {
            if (sb.length >= MAX_SCREEN_CHARS) break
            extractNodeText(node.getChildAt(i), sb, depth + 1)
        }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
    }
}

class OrbitAssistActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var assistChannel: MethodChannel? = null

    override fun getBackgroundMode(): BackgroundMode = BackgroundMode.transparent

    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val app = context.applicationContext as MainApplication
        val options = FlutterEngineGroup.Options(context)
            .setDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
            .setInitialRoute("/assistant")
        return app.flutterEngineGroup.createAndRunEngine(options)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        OrbitBridge.register(this, flutterEngine)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "orbit/hardware").setMethodCallHandler { call, result ->
            when (call.method) {
                "getInfo" -> result.success(HardwareActions.getHardwareInfo(this))
                else -> result.notImplemented()
            }
        }

        val app = application as MainApplication
        MethodChannel(messenger, "orbit/llm").setMethodCallHandler(app.llamaBridge)
        EventChannel(messenger, "orbit/llm_events").setStreamHandler(app.llamaBridge)

        MethodChannel(messenger, "orbit/whisper").setMethodCallHandler(app.whisperBridge)
        EventChannel(messenger, "orbit/whisper_events").setStreamHandler(app.whisperBridge)

        val channel = MethodChannel(messenger, "orbit/assistant")
        assistChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getScreenContext" -> result.success(AssistBridge.screenContext)
                "close" -> {
                    closeAssist()
                    result.success(true)
                }
                "openApp" -> {
                    val intent = Intent(this, MainActivity::class.java).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    closeAssist()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        AssistBridge.attachListener { captured ->
            mainHandler.post {
                assistChannel?.invokeMethod("onScreenContext", captured)
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            statusBarColor = Color.TRANSPARENT
            navigationBarColor = Color.TRANSPARENT
            setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        assistChannel?.invokeMethod("onHide", null)
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        assistChannel?.invokeMethod("onBack", null)
    }

    private fun closeAssist() {
        AssistBridge.detachListener()
        AssistBridge.finishSession()
        finish()
        overridePendingTransition(0, 0)
    }

    override fun onDestroy() {
        assistChannel?.setMethodCallHandler(null)
        assistChannel = null
        AssistBridge.detachListener()
        AssistBridge.finishSession()
        super.onDestroy()
    }
}
