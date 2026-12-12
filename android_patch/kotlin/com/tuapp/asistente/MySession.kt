package com.tuapp.asistente

import android.Manifest
import android.animation.ValueAnimator
import android.app.Activity
import android.app.assist.AssistStructure
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.ColorDrawable
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.voice.VoiceInteractionSession
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.text.Editable
import android.text.InputType
import android.text.Spannable
import android.text.SpannableStringBuilder
import android.text.TextWatcher
import android.text.style.StyleSpan
import android.util.Log
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsAnimation
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.lang.ref.WeakReference
import java.lang.reflect.Proxy
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.cos
import kotlin.math.sin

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

class OrbitAssistActivity : Activity() {

    companion object {
        private const val TAG = "OrbitAssistActivity"
        private const val API_URL = "https://orbit.dictolat.workers.dev/v1/chat"
        private const val BORDER_BASE = "#222530"
        private const val MAX_REPLY_HEIGHT_DP = 220
        private const val TYPE_TICK_MS = 45L
        private const val REQ_MIC = 1001

        @Volatile private var voskModel: Any? = null
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val netExecutor = Executors.newCachedThreadPool()
    private val ioExecutor = Executors.newSingleThreadExecutor()

    private lateinit var rootOverlay: FrameLayout
    private lateinit var cardWrapper: FrameLayout
    private lateinit var cardContainer: LinearLayout
    private lateinit var cardBg: GradientDrawable
    private lateinit var pulseBorder: PulseBorderView
    private lateinit var orbView: OrbitOrbView
    private lateinit var statusLabel: TextView
    private lateinit var screenChip: TextView
    private lateinit var replyScroll: MaxHeightScrollView
    private lateinit var replyText: TextView
    private lateinit var inputField: EditText
    private lateinit var micBtn: VectorIconView
    private lateinit var sendBtn: FrameLayout

    private var borderAnimator: ValueAnimator? = null
    private var screenContext = ""
    private var useScreenContext = true
    private var isBusy = false
    private var isListening = false
    private var isStartingVoice = false
    private var isTyping = false
    private var voiceGen = 0
    private var requestId = 0
    private var voskSpeechService: Any? = null
    private var nativeRecognizer: SpeechRecognizer? = null

    private var sessionChatId = ""
    private var sessionTitle = ""
    private val sessionMessages = mutableListOf<Pair<String, String>>()
    private val messagesLock = Any()

    private var typeRunnable: Runnable? = null
    private var dotsCount = 0
    private val dotsRunnable = object : Runnable {
        override fun run() {
            if (!isBusy) return
            dotsCount = (dotsCount + 1) % 4
            statusLabel.text = "Pensando" + ".".repeat(dotsCount)
            mainHandler.postDelayed(this, 380)
        }
    }

    private val borderBase by lazy { Color.parseColor(BORDER_BASE) }

    private fun dp(value: Int): Int = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, value.toFloat(), resources.displayMetrics
    ).toInt()

    private fun dpf(value: Float): Float = TypedValue.applyDimension(
        TypedValue.COMPLEX_UNIT_DIP, value, resources.displayMetrics
    )

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        window.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            statusBarColor = Color.TRANSPARENT
            navigationBarColor = Color.TRANSPARENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                setDecorFitsSystemWindows(false)
                setSoftInputMode(0x30)
            } else {
                setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
            }
        }

        setContentView(buildContentView())

        AssistBridge.attachListener { captured ->
            mainHandler.post {
                screenContext = captured
                if (screenContext.isNotEmpty()) {
                    useScreenContext = true
                    updateScreenChipStyle()
                    screenChip.visibility = View.VISIBLE
                } else {
                    screenChip.visibility = View.GONE
                }
            }
        }

        animateEnter()
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        setIntent(intent)
        resetConversationUi()
        updateSendButton(false)
        animateEnter()
    }

    override fun onResume() {
        super.onResume()
        orbView.resume()
    }

    override fun onPause() {
        super.onPause()
        orbView.pause()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_MIC) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                toggleMic()
            } else {
                showReply(
                    "Activa el permiso de micrófono dentro de Orbit primero.",
                    OrbitOrbView.MOOD_SAD, "Sin permiso de micrófono", typed = false
                )
            }
        }
    }

    private fun animateEnter() {
        cardWrapper.animate().cancel()
        cardWrapper.alpha = 0f
        cardWrapper.scaleX = 0.97f
        cardWrapper.scaleY = 0.97f
        cardWrapper.animate()
            .alpha(1f)
            .scaleX(1f)
            .scaleY(1f)
            .setDuration(180)
            .setInterpolator(DecelerateInterpolator())
            .start()
    }

    private fun buildContentView(): View {
        rootOverlay = FrameLayout(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
            setOnClickListener { closeSession() }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                setOnApplyWindowInsetsListener { _, insets ->
                    applyImeOffset(insets)
                    insets
                }
                setWindowInsetsAnimationCallback(
                    object : WindowInsetsAnimation.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                        override fun onProgress(
                            insets: WindowInsets,
                            runningAnimations: MutableList<WindowInsetsAnimation>
                        ): WindowInsets {
                            applyImeOffset(insets)
                            return insets
                        }

                        override fun onEnd(animation: WindowInsetsAnimation) {
                            super.onEnd(animation)
                            rootOverlay.rootWindowInsets?.let { applyImeOffset(it) }
                        }
                    }
                )
            }
        }

        cardBg = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dpf(28f)
            setColor(Color.parseColor("#F2111318"))
            setStroke(dp(1), borderBase)
        }

        cardWrapper = FrameLayout(this)

        cardContainer = CardLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = cardBg
            setPadding(dp(16), dp(14), dp(16), dp(14))
            isClickable = true
            isFocusable = true
        }

        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        orbView = OrbitOrbView(this).apply { setOnClickListener { poke() } }
        header.addView(orbView, LinearLayout.LayoutParams(dp(38), dp(38)))

        val titleCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), 0, dp(8), 0)
        }
        val titleText = TextView(this).apply {
            text = "Orbit"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15.5f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        statusLabel = TextView(this).apply {
            text = "Listo para ayudar"
            setTextColor(Color.parseColor("#8E95A5"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
        }
        titleCol.addView(titleText)
        titleCol.addView(statusLabel)
        header.addView(
            titleCol,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )

        screenChip = TextView(this).apply {
            text = "Pantalla"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            setPadding(dp(10), dp(5), dp(10), dp(5))
            visibility = View.GONE
            background = GradientDrawable().apply {
                cornerRadius = dpf(14f)
                setColor(Color.parseColor("#1AFFFFFF"))
                setStroke(dp(1), Color.parseColor("#4DFFFFFF"))
            }
            setOnClickListener {
                useScreenContext = !useScreenContext
                updateScreenChipStyle()
            }
        }
        header.addView(
            screenChip,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { marginEnd = dp(6) }
        )

        val openBtn = VectorIconView(this, VectorIconView.TYPE_OPEN).apply {
            setPadding(dp(8), dp(8), dp(8), dp(8))
            setOnClickListener { openMainApp() }
        }
        header.addView(openBtn, LinearLayout.LayoutParams(dp(34), dp(34)))

        val closeBtn = VectorIconView(this, VectorIconView.TYPE_CLOSE).apply {
            setPadding(dp(8), dp(8), dp(8), dp(8))
            setOnClickListener { closeSession() }
        }
        header.addView(closeBtn, LinearLayout.LayoutParams(dp(34), dp(34)))

        cardContainer.addView(header)

        replyText = TextView(this).apply {
            setTextColor(Color.parseColor("#F1F3F9"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            setLineSpacing(dpf(3.5f), 1.0f)
            setPadding(dp(4), dp(2), dp(4), dp(4))
        }
        replyScroll = MaxHeightScrollView(this, dp(MAX_REPLY_HEIGHT_DP)).apply {
            visibility = View.GONE
            isVerticalScrollBarEnabled = true
            background = GradientDrawable().apply {
                cornerRadius = dpf(18f)
                setColor(Color.parseColor("#0FFFFFFF"))
            }
            setPadding(dp(12), dp(10), dp(12), dp(10))
            addView(
                replyText,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.WRAP_CONTENT
                )
            )
        }
        cardContainer.addView(
            replyScroll,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(10) }
        )

        val inputRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(4), dp(6), dp(4))
            background = GradientDrawable().apply {
                cornerRadius = dpf(26f)
                setColor(Color.parseColor("#181B23"))
                setStroke(dp(1), Color.parseColor("#262A36"))
            }
        }

        micBtn = VectorIconView(this, VectorIconView.TYPE_MIC).apply {
            setPadding(dp(8), dp(8), dp(8), dp(8))
            setOnClickListener { toggleMic() }
        }
        inputRow.addView(micBtn, LinearLayout.LayoutParams(dp(40), dp(40)))

        inputField = EditText(this).apply {
            hint = "Pregunta a Orbit..."
            setHintTextColor(Color.parseColor("#7D8394"))
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            background = null
            isSingleLine = true
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            imeOptions = EditorInfo.IME_ACTION_SEND
            setPadding(dp(6), dp(10), dp(6), dp(10))
            setOnEditorActionListener { _, actionId, _ ->
                if (actionId == EditorInfo.IME_ACTION_SEND || actionId == EditorInfo.IME_ACTION_DONE) {
                    sendMessage()
                    true
                } else false
            }
            addTextChangedListener(object : TextWatcher {
                private var wasEmpty = true
                override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
                override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {}
                override fun afterTextChanged(s: Editable?) {
                    val empty = s.isNullOrBlank()
                    if (empty != wasEmpty) {
                        wasEmpty = empty
                        updateSendButton(!empty)
                    }
                }
            })
        }
        inputRow.addView(
            inputField,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )

        sendBtn = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
            }
            val arrow = VectorIconView(this@OrbitAssistActivity, VectorIconView.TYPE_SEND).apply {
                iconColor = Color.BLACK
            }
            addView(arrow, FrameLayout.LayoutParams(dp(22), dp(22), Gravity.CENTER))
            alpha = 0.32f
            setOnClickListener { sendMessage() }
        }
        inputRow.addView(sendBtn, LinearLayout.LayoutParams(dp(40), dp(40)))

        cardContainer.addView(
            inputRow,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { topMargin = dp(12) }
        )

        pulseBorder = PulseBorderView(this, dpf(28f), dpf(1.3f)).apply {
            visibility = View.GONE
            alpha = 0f
        }

        cardWrapper.addView(
            cardContainer,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT
            )
        )
        cardWrapper.addView(
            pulseBorder,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        rootOverlay.addView(
            cardWrapper,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM
            ).apply {
                leftMargin = dp(12)
                rightMargin = dp(12)
                bottomMargin = dp(24)
            }
        )

        return rootOverlay
    }

    private fun applyImeOffset(insets: WindowInsets) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        val imeBottom = insets.getInsets(WindowInsets.Type.ime()).bottom
        val navBottom = insets.getInsets(WindowInsets.Type.navigationBars()).bottom
        cardWrapper.translationY = -maxOf(imeBottom, navBottom).toFloat()
    }

    private fun updateSendButton(enabled: Boolean) {
        sendBtn.animate().cancel()
        sendBtn.animate()
            .alpha(if (enabled) 1f else 0.32f)
            .scaleX(if (enabled) 1f else 0.92f)
            .scaleY(if (enabled) 1f else 0.92f)
            .setDuration(120)
            .setInterpolator(OvershootInterpolator())
            .start()
    }

    private fun resetConversationUi() {
        requestId++
        isBusy = false
        cancelTyping()
        stopThinkingDots()
        synchronized(messagesLock) {
            sessionChatId = ""
            sessionTitle = ""
            sessionMessages.clear()
        }
        inputField.setText("")
        replyText.text = ""
        replyScroll.visibility = View.GONE
        statusLabel.text = "Listo para ayudar"
        orbView.setMood(OrbitOrbView.MOOD_NEUTRAL)
        stopBorderPulse()
    }

    private fun updateScreenChipStyle() {
        val bg = screenChip.background as? GradientDrawable ?: return
        if (useScreenContext) {
            screenChip.setTextColor(Color.WHITE)
            bg.setColor(Color.parseColor("#1FFFFFFF"))
            bg.setStroke(dp(1), Color.parseColor("#59FFFFFF"))
        } else {
            screenChip.setTextColor(Color.parseColor("#8E95A5"))
            bg.setColor(Color.parseColor("#181B23"))
            bg.setStroke(dp(1), borderBase)
        }
    }

    private fun startBorderPulse(activeColorHex: String) {
        borderAnimator?.cancel()
        pulseBorder.strokeColor = Color.parseColor(activeColorHex)
        pulseBorder.visibility = View.VISIBLE
        pulseBorder.invalidate()
        borderAnimator = ValueAnimator.ofFloat(0.18f, 0.92f).apply {
            duration = 950
            repeatMode = ValueAnimator.REVERSE
            repeatCount = ValueAnimator.INFINITE
            addUpdateListener { anim ->
                pulseBorder.alpha = anim.animatedValue as Float
            }
            start()
        }
    }

    private fun stopBorderPulse() {
        borderAnimator?.cancel()
        borderAnimator = null
        if (::pulseBorder.isInitialized) {
            pulseBorder.alpha = 0f
            pulseBorder.visibility = View.GONE
        }
    }

    private fun startThinkingDots() {
        dotsCount = 0
        mainHandler.removeCallbacks(dotsRunnable)
        mainHandler.post(dotsRunnable)
    }

    private fun stopThinkingDots() {
        mainHandler.removeCallbacks(dotsRunnable)
    }

    private fun cancelTyping() {
        typeRunnable?.let { mainHandler.removeCallbacks(it) }
        typeRunnable = null
        isTyping = false
    }

    private fun getUserToken(): String? {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return prefs.getString("flutter.orbit_api_token", null)
    }

    private fun saveAsync() {
        val (id, title, snapshot) = synchronized(messagesLock) {
            Triple(sessionChatId, sessionTitle, sessionMessages.toList())
        }
        if (id.isEmpty() || snapshot.isEmpty()) return
        ioExecutor.execute { saveSessionToChatStore(id, title, snapshot) }
    }

    private fun saveSessionToChatStore(
        chatId: String,
        title: String,
        messages: List<Pair<String, String>>
    ) {
        try {
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val raw = prefs.getString("flutter.orbit_chats", null)
            val list = mutableListOf<JSONObject>()
            if (!raw.isNullOrEmpty()) {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    if (obj.optString("id") != chatId) list.add(obj)
                }
            }

            val msgsArr = JSONArray()
            for ((role, text) in messages) {
                msgsArr.put(JSONObject().apply {
                    put("role", role)
                    put("text", text)
                })
            }
            list.add(0, JSONObject().apply {
                put("id", chatId)
                put("title", title)
                put("updated", System.currentTimeMillis())
                put("messages", msgsArr)
            })

            val finalArr = JSONArray()
            for (i in 0 until minOf(list.size, 50)) finalArr.put(list[i])
            prefs.edit().putString("flutter.orbit_chats", finalArr.toString()).apply()
        } catch (e: Exception) {
            Log.e(TAG, "No se pudo guardar el chat", e)
        }
    }

    private fun sendMessage() {
        val prompt = inputField.text.toString().trim()
        if (prompt.isEmpty() || isBusy) return
        if (isListening || isStartingVoice) stopVosk()

        cancelTyping()
        hideKeyboard()
        inputField.setText("")

        val token = getUserToken()
        if (token.isNullOrEmpty()) {
            showReply(
                "Inicia sesión en Orbit para usar el asistente.",
                OrbitOrbView.MOOD_SAD, "Sin sesión activa", typed = false
            )
            return
        }

        val apiMessages = JSONArray()
        synchronized(messagesLock) {
            if (sessionChatId.isEmpty()) {
                sessionChatId = System.currentTimeMillis().toString()
                sessionTitle = if (prompt.length > 42) prompt.substring(0, 42) + "..." else prompt
            }
            for ((role, text) in sessionMessages) {
                apiMessages.put(JSONObject().apply {
                    put("role", role)
                    put("content", text)
                })
            }
        }

        val finalPrompt = if (useScreenContext && screenContext.isNotEmpty()) {
            "Contenido visible en pantalla:\n$screenContext\n\nPregunta del usuario:\n$prompt"
        } else prompt

        apiMessages.put(JSONObject().apply {
            put("role", "user")
            put("content", finalPrompt)
        })

        synchronized(messagesLock) { sessionMessages.add(Pair("user", prompt)) }
        saveAsync()

        val myRequest = ++requestId
        isBusy = true
        replyScroll.visibility = View.GONE
        orbView.setMood(OrbitOrbView.MOOD_THINK)
        startBorderPulse("#DCE6F5")
        startThinkingDots()

        netExecutor.execute {
            try {
                val reply = requestReply(token, finalPrompt, apiMessages)
                synchronized(messagesLock) { sessionMessages.add(Pair("assistant", reply)) }
                saveAsync()

                val styled = buildStyledReply(reply)

                mainHandler.post {
                    if (myRequest != requestId) return@post
                    isBusy = false
                    stopThinkingDots()
                    showStyledReply(styled, OrbitOrbView.MOOD_HAPPY, "Listo", typed = true)
                }
            } catch (e: Exception) {
                Log.e(TAG, "Error de red", e)
                mainHandler.post {
                    if (myRequest != requestId) return@post
                    isBusy = false
                    stopThinkingDots()
                    stopBorderPulse()
                    showReply(
                        e.message ?: "No se pudo conectar",
                        OrbitOrbView.MOOD_SAD, "Error de conexión", typed = false
                    )
                }
            }
        }
    }

    private fun requestReply(token: String, finalPrompt: String, apiMessages: JSONArray): String {
        val conn = (URL(API_URL).openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 25000
            readTimeout = 45000
            doOutput = true
            useCaches = false
            setRequestProperty("Content-Type", "application/json")
            setRequestProperty("Authorization", "Bearer $token")
        }
        try {
            val body = JSONObject().apply {
                put("message", finalPrompt)
                put("messages", apiMessages)
            }
            conn.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }

            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val raw = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
            if (code != 200) throw Exception("Error $code")

            val reply = extractReply(JSONObject(raw)).trim()
            if (reply.isEmpty()) throw Exception("Respuesta vacía")
            return reply
        } finally {
            conn.disconnect()
        }
    }

    private fun extractReply(json: JSONObject): String {
        val keys = arrayOf("reply", "response", "text", "message", "answer", "result", "content")
        for (k in keys) {
            val v = json.opt(k)
            if (v is String && v.isNotEmpty()) return v
            if (v is JSONObject) {
                val nested = extractReply(v)
                if (nested.isNotEmpty()) return nested
            }
        }
        val choices = json.optJSONArray("choices")
        if (choices != null && choices.length() > 0) {
            val first = choices.optJSONObject(0)
            if (first != null) {
                val nested = extractReply(first)
                if (nested.isNotEmpty()) return nested
            }
        }
        val data = json.optJSONObject("data")
        if (data != null) return extractReply(data)
        return ""
    }

    private val codeBlockRegex = Regex("```[\\s\\S]*?```")
    private val boldRegex = Regex("\\*\\*(.+?)\\*\\*")

    private fun buildStyledReply(raw: String): SpannableStringBuilder {
        val cleaned = raw.replace(codeBlockRegex, "").replace("`", "").trim()
        val ssb = SpannableStringBuilder()
        var idx = 0
        for (match in boldRegex.findAll(cleaned)) {
            if (match.range.first > idx) ssb.append(cleaned.substring(idx, match.range.first))
            val start = ssb.length
            ssb.append(match.groupValues[1])
            ssb.setSpan(
                StyleSpan(Typeface.BOLD), start, ssb.length,
                Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
            )
            idx = match.range.last + 1
        }
        if (idx < cleaned.length) ssb.append(cleaned.substring(idx))
        return ssb
    }

    private fun showReply(raw: String, endMood: Int, endStatus: String, typed: Boolean) {
        showStyledReply(buildStyledReply(raw), endMood, endStatus, typed)
    }

    private fun showStyledReply(
        full: CharSequence,
        endMood: Int,
        endStatus: String,
        typed: Boolean
    ) {
        cancelTyping()
        replyText.text = ""
        replyScroll.animate().cancel()
        replyScroll.visibility = View.VISIBLE
        replyScroll.alpha = 0f
        replyScroll.animate()
            .alpha(1f)
            .setDuration(220)
            .setInterpolator(DecelerateInterpolator())
            .start()

        if (!typed || full.isEmpty()) {
            replyText.text = full
            finishReply(endMood, endStatus)
            return
        }

        val s = full.toString()
        val ends = ArrayList<Int>()
        var i = 0
        while (i < s.length) {
            while (i < s.length && !s[i].isWhitespace()) i++
            while (i < s.length && s[i].isWhitespace()) i++
            ends.add(i)
        }
        val step = maxOf(1, ends.size / 55)
        var pos = 0
        var lastLineCount = 0

        isTyping = true
        statusLabel.text = "Escribiendo..."
        orbView.setMood(OrbitOrbView.MOOD_CURIOUS)
        startBorderPulse("#5EEAD4")

        val runnable = object : Runnable {
            override fun run() {
                pos = minOf(pos + step, ends.size)
                replyText.text = full.subSequence(0, ends[pos - 1])
                val lines = replyText.lineCount
                if (lines > lastLineCount) {
                    lastLineCount = lines
                    replyScroll.post {
                        val d = replyText.height - replyScroll.height
                        if (d > 0) replyScroll.scrollTo(0, d)
                    }
                }
                if (pos < ends.size) {
                    mainHandler.postDelayed(this, TYPE_TICK_MS)
                } else {
                    isTyping = false
                    typeRunnable = null
                    finishReply(endMood, endStatus)
                }
            }
        }
        typeRunnable = runnable
        mainHandler.post(runnable)
    }

    private fun finishReply(endMood: Int, endStatus: String) {
        stopBorderPulse()
        statusLabel.text = endStatus
        orbView.setMood(endMood)
    }

    private fun findVoskModelDir(): File? {
        val roots = listOf(
            filesDir,
            cacheDir,
            getDir("flutter", Context.MODE_PRIVATE)
        )
        for (root in roots) {
            val found = scanForVoskModel(root, 0)
            if (found != null) return found
        }
        return null
    }

    private fun scanForVoskModel(dir: File?, depth: Int): File? {
        if (dir == null || !dir.isDirectory || depth > 4) return null
        if (File(dir, "conf/model.conf").exists()) return dir
        val children = dir.listFiles() ?: return null
        for (child in children) {
            if (child.isDirectory) {
                val found = scanForVoskModel(child, depth + 1)
                if (found != null) return found
            }
        }
        return null
    }

    private fun toggleMic() {
        if (isListening || isStartingVoice) {
            stopVosk()
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this, Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQ_MIC)
            return
        }

        cancelTyping()
        hideKeyboard()
        isStartingVoice = true
        val gen = ++voiceGen
        statusLabel.text = "Iniciando voz..."
        orbView.setMood(OrbitOrbView.MOOD_CURIOUS)

        val modelDir = findVoskModelDir()
        if (modelDir == null) {
            startNativeSpeechRecognizer(gen)
            return
        }

        netExecutor.execute {
            try {
                val modelClass = Class.forName("org.vosk.Model")
                val recClass = Class.forName("org.vosk.Recognizer")
                val serviceClass = Class.forName("org.vosk.android.SpeechService")
                val listenerClass = Class.forName("org.vosk.android.RecognitionListener")

                val model = voskModel ?: synchronized(OrbitAssistActivity::class.java) {
                    voskModel ?: modelClass.getConstructor(String::class.java)
                        .newInstance(modelDir.absolutePath)
                        .also { voskModel = it }
                }
                val recognizer = recClass.getConstructor(modelClass, Float::class.javaPrimitiveType)
                    .newInstance(model, 16000f)
                val service = serviceClass.getConstructor(recClass, Float::class.javaPrimitiveType)
                    .newInstance(recognizer, 16000f)

                if (gen != voiceGen) {
                    runCatching { serviceClass.getMethod("shutdown").invoke(service) }
                    return@execute
                }

                val listener = Proxy.newProxyInstance(
                    listenerClass.classLoader, arrayOf(listenerClass)
                ) { _, method, args ->
                    when (method.name) {
                        "hashCode" -> 0
                        "equals" -> false
                        "toString" -> "VoskAssistListener"
                        "onPartialResult" -> {
                            val raw = args?.firstOrNull()?.toString() ?: ""
                            val partial = try {
                                JSONObject(raw).optString("partial").trim()
                            } catch (_: Exception) { "" }
                            if (partial.isNotEmpty() && gen == voiceGen) {
                                mainHandler.post {
                                    if (gen != voiceGen) return@post
                                    inputField.setText(partial)
                                    inputField.setSelection(partial.length)
                                }
                            }
                            null
                        }
                        "onResult", "onFinalResult" -> {
                            val raw = args?.firstOrNull()?.toString() ?: ""
                            val text = try {
                                JSONObject(raw).optString("text").trim()
                            } catch (_: Exception) { "" }
                            if (text.isNotEmpty() && gen == voiceGen) {
                                mainHandler.post {
                                    if (gen != voiceGen) return@post
                                    stopVosk()
                                    inputField.setText(text)
                                    inputField.setSelection(text.length)
                                    sendMessage()
                                }
                            }
                            null
                        }
                        "onError", "onTimeout" -> {
                            mainHandler.post { if (gen == voiceGen) stopVosk() }
                            null
                        }
                        else -> null
                    }
                }

                voskSpeechService = service
                serviceClass.getMethod("startListening", listenerClass).invoke(service, listener)

                mainHandler.post {
                    if (gen != voiceGen) return@post
                    isStartingVoice = false
                    isListening = true
                    micBtn.iconColor = Color.parseColor("#5EEAD4")
                    micBtn.invalidate()
                    statusLabel.text = "Escuchando..."
                    startBorderPulse("#5EEAD4")
                }
            } catch (e: Exception) {
                Log.e(TAG, "Vosk no disponible, usando reconocimiento nativo", e)
                mainHandler.post {
                    if (gen == voiceGen) startNativeSpeechRecognizer(gen)
                }
            }
        }
    }

    private fun startNativeSpeechRecognizer(gen: Int) {
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            stopVosk()
            statusLabel.text = "Voz no disponible"
            orbView.setMood(OrbitOrbView.MOOD_SAD)
            return
        }
        try {
            nativeRecognizer?.destroy()
            val recognizer = SpeechRecognizer.createSpeechRecognizer(this)
            nativeRecognizer = recognizer
            recognizer.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {
                    if (gen != voiceGen) return
                    isStartingVoice = false
                    isListening = true
                    micBtn.iconColor = Color.parseColor("#5EEAD4")
                    micBtn.invalidate()
                    statusLabel.text = "Escuchando..."
                    startBorderPulse("#5EEAD4")
                }

                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}

                override fun onError(error: Int) {
                    if (gen == voiceGen) stopVosk()
                }

                override fun onPartialResults(partialResults: Bundle?) {
                    if (gen != voiceGen) return
                    val partial = partialResults
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.firstOrNull()?.trim() ?: ""
                    if (partial.isNotEmpty()) {
                        inputField.setText(partial)
                        inputField.setSelection(partial.length)
                    }
                }

                override fun onResults(results: Bundle?) {
                    if (gen != voiceGen) return
                    val text = results
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.firstOrNull()?.trim() ?: ""
                    stopVosk()
                    if (text.isNotEmpty()) {
                        inputField.setText(text)
                        inputField.setSelection(text.length)
                        sendMessage()
                    }
                }

                override fun onEvent(eventType: Int, params: Bundle?) {}
            })

            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                )
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "es-ES")
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            }
            recognizer.startListening(intent)
        } catch (e: Exception) {
            Log.e(TAG, "Error al iniciar SpeechRecognizer", e)
            if (gen == voiceGen) {
                stopVosk()
                statusLabel.text = "Voz no disponible"
                orbView.setMood(OrbitOrbView.MOOD_SAD)
            }
        }
    }

    private fun stopVosk() {
        voiceGen++
        isListening = false
        isStartingVoice = false
        micBtn.iconColor = Color.parseColor("#8E95A5")
        micBtn.invalidate()
        if (!isBusy && !isTyping) {
            stopBorderPulse()
            statusLabel.text = "Listo para ayudar"
            orbView.setMood(OrbitOrbView.MOOD_NEUTRAL)
        }
        nativeRecognizer?.let { rec ->
            nativeRecognizer = null
            runCatching {
                rec.stopListening()
                rec.destroy()
            }
        }
        val service = voskSpeechService
        voskSpeechService = null
        if (service != null) {
            netExecutor.execute {
                try {
                    service.javaClass.getMethod("stop").invoke(service)
                    service.javaClass.getMethod("shutdown").invoke(service)
                } catch (_: Exception) {}
            }
        }
    }

    private fun hideKeyboard() {
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
        imm?.hideSoftInputFromWindow(inputField.windowToken, 0)
        inputField.clearFocus()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            rootOverlay.postDelayed({
                rootOverlay.rootWindowInsets?.let { applyImeOffset(it) }
            }, 180)
        }
    }

    private fun openMainApp() {
        stopVosk()
        hideKeyboard()
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        closeSession()
    }

    private fun closeSession() {
        stopVosk()
        hideKeyboard()
        AssistBridge.detachListener()
        AssistBridge.finishSession()
        finish()
        overridePendingTransition(0, 0)
    }

    override fun onBackPressed() {
        if (inputField.hasFocus()) {
            hideKeyboard()
            return
        }
        closeSession()
    }

    override fun onDestroy() {
        requestId++
        cancelTyping()
        stopThinkingDots()
        stopVosk()
        stopBorderPulse()
        orbView.pause()
        AssistBridge.detachListener()
        AssistBridge.finishSession()
        netExecutor.shutdown()
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private class CardLayout(context: Context) : LinearLayout(context) {
        override fun hasOverlappingRendering(): Boolean = false
    }

    private class PulseBorderView(
        context: Context,
        private val cornerRadius: Float,
        strokeWidthPx: Float
    ) : View(context) {
        var strokeColor: Int = Color.WHITE
            set(value) {
                field = value
                paint.color = value
            }

        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = strokeWidthPx
            color = strokeColor
        }
        private val rect = RectF()
        private val half = strokeWidthPx / 2f

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            if (width <= 0 || height <= 0) return
            rect.set(half, half, width.toFloat() - half, height.toFloat() - half)
            canvas.drawRoundRect(rect, cornerRadius, cornerRadius, paint)
        }
    }

    private class MaxHeightScrollView(
        context: Context,
        private val maxHeightPx: Int
    ) : ScrollView(context) {
        override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
            super.onMeasure(
                widthMeasureSpec,
                MeasureSpec.makeMeasureSpec(maxHeightPx, MeasureSpec.AT_MOST)
            )
        }
    }

    private class OrbitOrbView(context: Context) : View(context) {
        companion object {
            const val MOOD_NEUTRAL = 0
            const val MOOD_THINK = 1
            const val MOOD_HAPPY = 2
            const val MOOD_SAD = 3
            const val MOOD_CURIOUS = 4
        }

        private var mood = MOOD_NEUTRAL
        private var phase = 0f
        private var isBlinking = false
        private var isActive = false
        private var happyBoost = 0f
        private val blinkHandler = Handler(Looper.getMainLooper())

        private val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
        private val headPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        private val visorPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#0B0D12")
        }
        private val eyePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        private val browPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }

        private val rect = RectF()
        private var animator: ValueAnimator? = null

        private var haloShader: LinearGradient? = null
        private var haloKeyMood = -1
        private var haloKeyR = -1f

        private val thinkGlow = Color.parseColor("#44DCE6F5")
        private val curiousGlow = Color.parseColor("#445EEAD4")
        private val thinkRing = Color.parseColor("#CBD5E1")
        private val curiousRing = Color.parseColor("#5EEAD4")
        private val thinkEye = Color.parseColor("#E2E8F0")
        private val curiousEye = Color.parseColor("#99F6E4")

        private val blinkRunnable = object : Runnable {
            override fun run() {
                if (!isActive) return
                isBlinking = true
                invalidate()
                blinkHandler.postDelayed({
                    isBlinking = false
                    invalidate()
                    if (isActive) blinkHandler.postDelayed(this, 3600)
                }, 140)
            }
        }

        private fun needsAnimation(): Boolean =
            mood == MOOD_THINK || mood == MOOD_CURIOUS || happyBoost > 0f

        fun setMood(newMood: Int) {
            if (newMood == MOOD_HAPPY && mood != MOOD_HAPPY) happyBoost = 1f
            mood = newMood
            if (needsAnimation()) {
                ensureAnimator()
            } else {
                animator?.cancel()
                animator = null
                phase = 0f
            }
            invalidate()
        }

        fun poke() {
            setMood(MOOD_HAPPY)
            blinkHandler.postDelayed({
                if (mood == MOOD_HAPPY) setMood(MOOD_NEUTRAL)
            }, 900)
        }

        private fun ensureAnimator() {
            if (!isActive || !needsAnimation() || animator?.isRunning == true) return
            animator = ValueAnimator.ofFloat(0f, 1f).apply {
                duration = 1000
                repeatCount = ValueAnimator.INFINITE
                var last = System.nanoTime()
                addUpdateListener {
                    val now = System.nanoTime()
                    val dt = ((now - last) / 1_000_000_000f).coerceIn(0f, 0.05f)
                    last = now
                    phase += dt
                    if (happyBoost > 0f) happyBoost = maxOf(0f, happyBoost - dt * 2.2f)
                    invalidate()
                    if (!needsAnimation()) {
                        it.cancel()
                        animator = null
                    }
                }
                start()
            }
        }

        fun resume() {
            isActive = true
            blinkHandler.removeCallbacksAndMessages(null)
            blinkHandler.postDelayed(blinkRunnable, 2200)
            ensureAnimator()
            invalidate()
        }

        fun pause() {
            isActive = false
            blinkHandler.removeCallbacksAndMessages(null)
            animator?.cancel()
            animator = null
        }

        override fun onDetachedFromWindow() {
            pause()
            super.onDetachedFromWindow()
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return

            val thinking = mood == MOOD_THINK || mood == MOOD_CURIOUS
            val bob = if (thinking) sin(phase * 3f) * h * 0.03f else 0f
            val breath = 1f + (if (thinking) sin(phase * 2f) * 0.03f else 0f) + happyBoost * 0.12f
            val cx = w / 2f
            val cy = h / 2f + bob
            val r = minOf(w, h) * 0.37f * breath

            if (thinking) {
                if (haloShader == null || haloKeyMood != mood || haloKeyR != r) {
                    haloShader = LinearGradient(
                        -r, -r, r, r,
                        if (mood == MOOD_THINK) thinkGlow else curiousGlow,
                        Color.TRANSPARENT, Shader.TileMode.CLAMP
                    )
                    haloKeyMood = mood
                    haloKeyR = r
                }
                haloPaint.shader = haloShader
                canvas.save()
                canvas.translate(cx, cy)
                canvas.drawCircle(0f, 0f, r * 1.28f, haloPaint)
                canvas.restore()

                ringPaint.color = if (mood == MOOD_THINK) thinkRing else curiousRing
                ringPaint.strokeWidth = r * 0.1f
                val startAngle = (phase * 220f) % 360f
                rect.set(cx - r * 1.15f, cy - r * 1.15f, cx + r * 1.15f, cy + r * 1.15f)
                canvas.drawArc(rect, startAngle, 110f, false, ringPaint)
            }

            canvas.drawCircle(cx, cy, r, headPaint)

            val vw = r * 1.38f
            val vh = r * 0.96f
            rect.set(cx - vw / 2f, cy - vh / 2f, cx + vw / 2f, cy + vh / 2f)
            canvas.drawRoundRect(rect, vh * 0.48f, vh * 0.48f, visorPaint)

            val lookX = when (mood) {
                MOOD_THINK -> cos(phase * 2f) * r * 0.1f
                MOOD_CURIOUS -> sin(phase * 2f) * r * 0.08f
                else -> 0f
            }
            val lookY = when (mood) {
                MOOD_THINK -> -r * 0.08f
                MOOD_SAD -> r * 0.05f
                else -> 0f
            }

            val eyeSep = r * 0.34f
            val eyeW = r * 0.22f
            val eyeH = if (isBlinking) r * 0.06f else r * 0.40f

            eyePaint.color = when (mood) {
                MOOD_CURIOUS -> curiousEye
                MOOD_THINK -> thinkEye
                else -> Color.WHITE
            }

            for (side in intArrayOf(-1, 1)) {
                val ex = cx + side * eyeSep + lookX
                val ey = cy + lookY
                rect.set(ex - eyeW / 2f, ey - eyeH / 2f, ex + eyeW / 2f, ey + eyeH / 2f)
                canvas.drawRoundRect(rect, eyeW * 0.5f, eyeW * 0.5f, eyePaint)

                if (mood == MOOD_SAD || mood == MOOD_THINK) {
                    browPaint.strokeWidth = r * 0.08f
                    browPaint.color = eyePaint.color
                    val by = ey - r * 0.27f
                    val tilt = if (mood == MOOD_SAD) side * -r * 0.08f else side * r * 0.05f
                    canvas.drawLine(
                        ex - eyeW * 0.65f, by - tilt,
                        ex + eyeW * 0.65f, by + tilt,
                        browPaint
                    )
                }
            }
        }
    }

    private class VectorIconView(context: Context, private val type: Int) : View(context) {
        companion object {
            const val TYPE_CLOSE = 1
            const val TYPE_OPEN = 2
            const val TYPE_MIC = 3
            const val TYPE_SEND = 4
        }

        var iconColor: Int = Color.parseColor("#8E95A5")
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        private val rect = RectF()

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return

            val pad = minOf(w, h) * 0.28f
            paint.color = iconColor
            paint.strokeWidth = minOf(w, h) * 0.09f

            when (type) {
                TYPE_CLOSE -> {
                    canvas.drawLine(pad, pad, w - pad, h - pad, paint)
                    canvas.drawLine(w - pad, pad, pad, h - pad, paint)
                }
                TYPE_OPEN -> {
                    canvas.drawLine(pad, h - pad, w - pad, pad, paint)
                    canvas.drawLine(w - pad * 1.8f, pad, w - pad, pad, paint)
                    canvas.drawLine(w - pad, pad, w - pad, pad * 1.8f, paint)
                }
                TYPE_MIC -> {
                    val cx = w / 2f
                    val mw = w * 0.22f
                    rect.set(cx - mw / 2f, pad, cx + mw / 2f, h * 0.58f)
                    canvas.drawRoundRect(rect, mw / 2f, mw / 2f, paint)
                    val arcW = w * 0.42f
                    rect.set(cx - arcW / 2f, h * 0.34f, cx + arcW / 2f, h * 0.70f)
                    canvas.drawArc(rect, 0f, 180f, false, paint)
                    canvas.drawLine(cx, h * 0.70f, cx, h - pad, paint)
                }
                TYPE_SEND -> {
                    val cx = w / 2f
                    canvas.drawLine(cx, h - pad, cx, pad, paint)
                    canvas.drawLine(cx - w * 0.2f, pad + h * 0.2f, cx, pad, paint)
                    canvas.drawLine(cx + w * 0.2f, pad + h * 0.2f, cx, pad, paint)
                }
            }
        }
    }
}
