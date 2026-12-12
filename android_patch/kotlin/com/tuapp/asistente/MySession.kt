package com.tuapp.asistente

import android.app.assist.AssistStructure
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.service.voice.VoiceInteractionSession
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs.BackgroundMode
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.Locale
import java.util.concurrent.Executors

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
    private val mainHandler = Handler(Looper.getMainLooper())
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private val pendingCallbacks = mutableListOf<() -> Unit>()
    private var pendingSpeakResult: MethodChannel.Result? = null
    private var pendingUtteranceId: String? = null
    private var utteranceSeq = 0
    private var torchState = false

    private val knownNames = mapOf(
        "sfb" to "Mateo",
        "sfg" to "Sofía",
        "sfe" to "Valeria",
        "sfd" to "Diego",
        "esd" to "Camila",
        "ese" to "Lucas",
        "esf" to "Lucía",
        "eea" to "Elena",
        "eeb" to "Daniel",
        "eec" to "Paula",
        "eed" to "Carlos",
        "eef" to "Andrés"
    )

    private val fallbackNames = listOf(
        "Mateo", "Sofía", "Lucas", "Valentina",
        "Diego", "Camila", "Daniel", "Lucía",
        "Andrés", "Elena", "Gabriel", "Paula",
        "Tomás", "Renata", "Sebastián", "Valeria"
    )

    private fun resolveVoiceLabel(voiceName: String, country: String, index: Int): String {
        val parts = voiceName.lowercase(Locale.ROOT).split("-")
        val code = parts.firstOrNull { knownNames.containsKey(it) }
        val person = knownNames[code] ?: fallbackNames[index % fallbackNames.size]
        val region = if (country.isNotEmpty()) country.uppercase(Locale.ROOT) else "ES"
        return "$person ($region)"
    }

    private fun hasGoogleTts(context: Context): Boolean {
        return runCatching {
            context.packageManager.getPackageInfo("com.google.android.tts", 0)
            true
        }.getOrDefault(false)
    }

    private fun completePendingSpeak(success: Boolean) {
        mainHandler.post {
            val res = pendingSpeakResult
            pendingSpeakResult = null
            pendingUtteranceId = null
            res?.success(success)
        }
    }

    private fun ensureTts(context: Context, onReady: () -> Unit) {
        val current = tts
        if (current != null && ttsReady) {
            onReady()
            return
        }
        pendingCallbacks.add(onReady)
        if (current == null) {
            val appCtx = context.applicationContext
            val enginePkg = if (hasGoogleTts(appCtx)) "com.google.android.tts" else null
            val listener = TextToSpeech.OnInitListener { status ->
                ttsReady = (status == TextToSpeech.SUCCESS)
                if (ttsReady) {
                    tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(utteranceId: String?) {}
                        override fun onDone(utteranceId: String?) {
                            if (utteranceId == pendingUtteranceId) {
                                completePendingSpeak(true)
                            }
                        }
                        @Deprecated("Deprecated in Java")
                        override fun onError(utteranceId: String?) {
                            if (utteranceId == pendingUtteranceId) {
                                completePendingSpeak(false)
                            }
                        }
                        override fun onError(utteranceId: String?, errorCode: Int) {
                            if (utteranceId == pendingUtteranceId) {
                                completePendingSpeak(false)
                            }
                        }
                    })
                }
                val callbacks = pendingCallbacks.toList()
                pendingCallbacks.clear()
                callbacks.forEach { it() }
            }
            tts = if (enginePkg != null) {
                TextToSpeech(appCtx, listener, enginePkg)
            } else {
                TextToSpeech(appCtx, listener)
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
                            result.success(emptyList<Any>())
                            return@ensureTts
                        }
                        val allVoices = tts?.voices.orEmpty()
                        val spanish = allVoices.filter {
                            it.locale.language.equals("es", ignoreCase = true)
                        }
                        val source = if (spanish.isNotEmpty()) spanish else allVoices.toList()
                        val sorted = source.sortedWith(
                            compareBy({ it.isNetworkConnectionRequired }, { it.locale.country }, { it.name })
                        )
                        val list = sorted.mapIndexed { index, v ->
                            mapOf(
                                "id" to v.name,
                                "name" to resolveVoiceLabel(v.name, v.locale.country, index),
                                "locale" to v.locale.toLanguageTag()
                            )
                        }
                        result.success(list)
                    }
                }
                "speak" -> {
                    val text = call.argument<String>("text")?.trim().orEmpty()
                    val voiceId = call.argument<String>("voice")?.trim().orEmpty()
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
                        completePendingSpeak(false)
                        if (voiceId.isNotEmpty()) {
                            engine.voices?.firstOrNull { it.name == voiceId }?.let {
                                engine.voice = it
                            }
                        } else {
                            engine.language = Locale("es", "ES")
                        }
                        val uttId = "orbit_${++utteranceSeq}"
                        pendingUtteranceId = uttId
                        pendingSpeakResult = result
                        val rc = engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, uttId)
                        if (rc != TextToSpeech.SUCCESS) {
                            completePendingSpeak(false)
                        }
                    }
                }
                "stop" -> {
                    completePendingSpeak(false)
                    runCatching { tts?.stop() }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "orbit/actions").setMethodCallHandler { call, result ->
            when (call.method) {
                "flashlight" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: !torchState
                    result.success(setFlashlight(context, enabled))
                }
                "openApp" -> {
                    val name = call.argument<String>("name")?.trim().orEmpty()
                    result.success(openAppByName(context, name))
                }
                "openSettings" -> {
                    val target = call.argument<String>("target")?.trim().orEmpty()
                    result.success(openSettingsScreen(context, target))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setFlashlight(context: Context, enabled: Boolean): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return runCatching {
            val cm = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
            for (id in cm.cameraIdList) {
                val chars = cm.getCameraCharacteristics(id)
                val hasFlash = chars.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                if (hasFlash) {
                    cm.setTorchMode(id, enabled)
                    torchState = enabled
                    return@runCatching true
                }
            }
            false
        }.getOrDefault(false)
    }

    private fun openAppByName(context: Context, query: String): Boolean {
        if (query.isEmpty()) return false
        return runCatching {
            val pm = context.packageManager
            val mainIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            val apps = pm.queryIntentActivities(mainIntent, 0)
            val q = query.lowercase(Locale.getDefault())
            val match = apps.firstOrNull {
                it.loadLabel(pm).toString().lowercase(Locale.getDefault()) == q
            } ?: apps.firstOrNull {
                it.loadLabel(pm).toString().lowercase(Locale.getDefault()).contains(q)
            } ?: return@runCatching false

            val launchIntent = pm.getLaunchIntentForPackage(match.activityInfo.packageName)
                ?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                ?: return@runCatching false
            context.startActivity(launchIntent)
            true
        }.getOrDefault(false)
    }

    private fun openSettingsScreen(context: Context, target: String): Boolean {
        val action = when (target.lowercase(Locale.getDefault())) {
            "wifi", "wi-fi", "internet" -> Settings.ACTION_WIFI_SETTINGS
            "bluetooth" -> Settings.ACTION_BLUETOOTH_SETTINGS
            "sound", "sonido", "volumen" -> Settings.ACTION_SOUND_SETTINGS
            "display", "pantalla", "brillo" -> Settings.ACTION_DISPLAY_SETTINGS
            "location", "ubicacion", "gps" -> Settings.ACTION_LOCATION_SOURCE_SETTINGS
            "battery", "bateria" -> Settings.ACTION_BATTERY_SAVER_SETTINGS
            "apps", "aplicaciones" -> Settings.ACTION_APPLICATION_SETTINGS
            else -> Settings.ACTION_SETTINGS
        }
        return runCatching {
            context.startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        }.getOrDefault(false)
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

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orbit/assistant")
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
