package com.tuapp.asistente

import android.Manifest
import android.animation.ValueAnimator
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
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.voice.VoiceInteractionSession
import android.text.InputType
import android.text.Spannable
import android.text.SpannableStringBuilder
import android.text.style.StyleSpan
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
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
import java.lang.reflect.Proxy
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import kotlin.math.cos
import kotlin.math.sin

class MySession(context: Context) : VoiceInteractionSession(context) {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    private lateinit var rootOverlay: FrameLayout
    private lateinit var cardContainer: LinearLayout
    private lateinit var cardBg: GradientDrawable
    private lateinit var orbView: OrbitOrbView
    private lateinit var statusLabel: TextView
    private lateinit var screenChip: TextView
    private lateinit var replyScroll: ScrollView
    private lateinit var replyText: TextView
    private lateinit var inputField: EditText
    private lateinit var micBtn: VectorIconView
    private lateinit var sendBtn: FrameLayout

    private var borderAnimator: ValueAnimator? = null
    private var screenContext = ""
    private var useScreenContext = true
    private var isBusy = false
    private var isListening = false
    private var voskSpeechService: Any? = null

    private fun dp(value: Int): Int {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            context.resources.displayMetrics
        ).toInt()
    }

    private fun dpf(value: Float): Float {
        return TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value,
            context.resources.displayMetrics
        )
    }

    override fun onCreateContentView(): View {
        rootOverlay = FrameLayout(context).apply {
            setBackgroundColor(Color.TRANSPARENT)
            setOnClickListener {
                closeSession()
            }
            setOnApplyWindowInsetsListener { v, insets ->
                val imeBottom = insets.getInsets(WindowInsets.Type.ime()).bottom
                val navBottom = insets.getInsets(WindowInsets.Type.navigationBars()).bottom
                val bottomPad = maxOf(imeBottom, navBottom)
                v.setPadding(0, 0, 0, bottomPad)
                insets
            }
        }

        cardBg = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dpf(28f)
            setColor(Color.parseColor("#F5101117"))
            setStroke(dp(1), Color.parseColor("#2A2C38"))
        }

        cardContainer = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            background = cardBg
            setPadding(dp(16), dp(14), dp(16), dp(14))
            isClickable = true
            isFocusable = true
        }

        val header = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }

        orbView = OrbitOrbView(context).apply {
            setOnClickListener {
                poke()
            }
        }
        header.addView(orbView, LinearLayout.LayoutParams(dp(40), dp(40)))

        val titleCol = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(10), 0, dp(8), 0)
        }

        val titleText = TextView(context).apply {
            text = "Orbit"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f)
            typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        statusLabel = TextView(context).apply {
            text = "Listo para ayudar"
            setTextColor(Color.parseColor("#8C8E9E"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
        }
        titleCol.addView(titleText)
        titleCol.addView(statusLabel)
        header.addView(
            titleCol,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )

        screenChip = TextView(context).apply {
            text = "Pantalla"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f)
            setPadding(dp(10), dp(5), dp(10), dp(5))
            visibility = View.GONE
            background = GradientDrawable().apply {
                cornerRadius = dpf(14f)
                setColor(Color.parseColor("#267C6BFF"))
                setStroke(dp(1), Color.parseColor("#667C6BFF"))
            }
            setOnClickListener {
                useScreenContext = !useScreenContext
                updateScreenChipStyle()
            }
        }
        val chipLp = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            marginEnd = dp(6)
        }
        header.addView(screenChip, chipLp)

        val openBtn = VectorIconView(context, VectorIconView.TYPE_OPEN).apply {
            setPadding(dp(8), dp(8), dp(8), dp(8))
            setOnClickListener { openMainApp() }
        }
        header.addView(openBtn, LinearLayout.LayoutParams(dp(34), dp(34)))

        val closeBtn = VectorIconView(context, VectorIconView.TYPE_CLOSE).apply {
            setPadding(dp(8), dp(8), dp(8), dp(8))
            setOnClickListener { closeSession() }
        }
        header.addView(closeBtn, LinearLayout.LayoutParams(dp(34), dp(34)))

        cardContainer.addView(header)

        replyText = TextView(context).apply {
            setTextColor(Color.parseColor("#EAEBF2"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f)
            setLineSpacing(dpf(3f), 1.0f)
        }
        replyScroll = ScrollView(context).apply {
            visibility = View.GONE
            isVerticalScrollBarEnabled = true
            addView(
                replyText,
                FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.MATCH_PARENT,
                    FrameLayout.LayoutParams.WRAP_CONTENT
                )
            )
        }
        val replyLp = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            topMargin = dp(10)
        }
        cardContainer.addView(replyScroll, replyLp)

        val inputRow = LinearLayout(context).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(6), dp(4), dp(6), dp(4))
            background = GradientDrawable().apply {
                cornerRadius = dpf(26f)
                setColor(Color.parseColor("#181A22"))
                setStroke(dp(1), Color.parseColor("#272936"))
            }
        }
        val inputRowLp = LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply {
            topMargin = dp(12)
        }

        micBtn = VectorIconView(context, VectorIconView.TYPE_MIC).apply {
            setPadding(dp(8), dp(8), dp(8), dp(8))
            setOnClickListener { toggleMic() }
        }
        inputRow.addView(micBtn, LinearLayout.LayoutParams(dp(40), dp(40)))

        inputField = EditText(context).apply {
            hint = "Pregunta a Orbit..."
            setHintTextColor(Color.parseColor("#7D8091"))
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
                } else {
                    false
                }
            }
        }
        inputRow.addView(
            inputField,
            LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        )

        sendBtn = FrameLayout(context).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
            }
            val arrow = VectorIconView(context, VectorIconView.TYPE_SEND).apply {
                iconColor = Color.BLACK
            }
            addView(
                arrow,
                FrameLayout.LayoutParams(dp(22), dp(22), Gravity.CENTER)
            )
            setOnClickListener { sendMessage() }
        }
        inputRow.addView(sendBtn, LinearLayout.LayoutParams(dp(42), dp(42)))

        cardContainer.addView(inputRow, inputRowLp)

        val cardLp = FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT,
            FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.BOTTOM
        ).apply {
            leftMargin = dp(12)
            rightMargin = dp(12)
            bottomMargin = dp(14)
        }
        rootOverlay.addView(cardContainer, cardLp)

        return rootOverlay
    }

    private fun updateScreenChipStyle() {
        val bg = screenChip.background as? GradientDrawable ?: return
        if (useScreenContext) {
            screenChip.setTextColor(Color.WHITE)
            bg.setColor(Color.parseColor("#287C6BFF"))
            bg.setStroke(dp(1), Color.parseColor("#7C6BFF"))
        } else {
            screenChip.setTextColor(Color.parseColor("#8C8E9E"))
            bg.setColor(Color.parseColor("#181A22"))
            bg.setStroke(dp(1), Color.parseColor("#2A2C38"))
        }
    }

    private fun startBorderPulse(activeColorHex: String) {
        borderAnimator?.cancel()
        val baseColor = Color.parseColor("#2A2C38")
        val targetColor = Color.parseColor(activeColorHex)
        borderAnimator = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 950
            repeatMode = ValueAnimator.REVERSE
            repeatCount = ValueAnimator.INFINITE
            addUpdateListener { anim ->
                val f = anim.animatedValue as Float
                val blended = blendColors(baseColor, targetColor, f)
                cardBg.setStroke(dp(1) + (f * dpf(0.8f)).toInt(), blended)
            }
            start()
        }
    }

    private fun stopBorderPulse() {
        borderAnimator?.cancel()
        borderAnimator = null
        cardBg.setStroke(dp(1), Color.parseColor("#2A2C38"))
    }

    private fun blendColors(c1: Int, c2: Int, ratio: Float): Int {
        val inv = 1f - ratio
        val a = (Color.alpha(c1) * inv + Color.alpha(c2) * ratio).toInt()
        val r = (Color.red(c1) * inv + Color.red(c2) * ratio).toInt()
        val g = (Color.green(c1) * inv + Color.green(c2) * ratio).toInt()
        val b = (Color.blue(c1) * inv + Color.blue(c2) * ratio).toInt()
        return Color.argb(a, r, g, b)
    }

    private fun getUserToken(): String? {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        return prefs.getString("flutter.orbit_api_token", null)
    }

    private fun sendMessage() {
        val prompt = inputField.text.toString().trim()
        if (prompt.isEmpty() || isBusy) return
        if (isListening) stopVosk()

        hideKeyboard()
        inputField.setText("")

        val token = getUserToken()
        if (token.isNullOrEmpty()) {
            showReply("Inicia sesión en Orbit para usar el asistente.")
            orbView.setMood(OrbitOrbView.MOOD_SAD)
            statusLabel.text = "Sin sesión activa"
            return
        }

        isBusy = true
        replyScroll.visibility = View.GONE
        statusLabel.text = "Pensando..."
        orbView.setMood(OrbitOrbView.MOOD_THINK)
        startBorderPulse("#7C6BFF")

        val finalPrompt = if (useScreenContext && screenContext.isNotEmpty()) {
            "Contenido visible en pantalla:\n$screenContext\n\nPregunta del usuario:\n$prompt"
        } else {
            prompt
        }

        executor.execute {
            try {
                val url = URL("https://orbit.dictolat.workers.dev/v1/chat")
                val conn = (url.openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 25000
                    readTimeout = 45000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    setRequestProperty("Authorization", "Bearer $token")
                }

                val msgObj = JSONObject().apply {
                    put("role", "user")
                    put("content", finalPrompt)
                }
                val body = JSONObject().apply {
                    put("message", finalPrompt)
                    put("messages", JSONArray().put(msgObj))
                }

                conn.outputStream.use { os ->
                    os.write(body.toString().toByteArray(Charsets.UTF_8))
                }

                val code = conn.responseCode
                val stream = if (code in 200..299) conn.inputStream else conn.errorStream
                val raw = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
                conn.disconnect()

                if (code != 200) {
                    throw Exception("Error $code")
                }

                val reply = extractReply(JSONObject(raw)).trim()
                if (reply.isEmpty()) {
                    throw Exception("Respuesta vacía")
                }

                mainHandler.post {
                    isBusy = false
                    stopBorderPulse()
                    statusLabel.text = "Listo"
                    orbView.setMood(OrbitOrbView.MOOD_HAPPY)
                    showReply(reply)
                }
            } catch (e: Exception) {
                mainHandler.post {
                    isBusy = false
                    stopBorderPulse()
                    statusLabel.text = "Error de conexión"
                    orbView.setMood(OrbitOrbView.MOOD_SAD)
                    showReply(e.message ?: "No se pudo conectar")
                }
            }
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

    private fun showReply(raw: String) {
        val cleaned = raw
            .replace(Regex("```[\\s\\S]*?```"), "")
            .replace("`", "")
            .trim()
        val ssb = SpannableStringBuilder()
        var idx = 0
        val boldRegex = Regex("\\*\\*(.+?)\\*\\*")
        for (match in boldRegex.findAll(cleaned)) {
            if (match.range.first > idx) {
                ssb.append(cleaned.substring(idx, match.range.first))
            }
            val start = ssb.length
            ssb.append(match.groupValues[1])
            ssb.setSpan(
                StyleSpan(Typeface.BOLD),
                start,
                ssb.length,
                Spannable.SPAN_EXCLUSIVE_EXCLUSIVE
            )
            idx = match.range.last + 1
        }
        if (idx < cleaned.length) {
            ssb.append(cleaned.substring(idx))
        }

        replyText.text = ssb
        replyScroll.visibility = View.VISIBLE
        replyScroll.layoutParams = replyScroll.layoutParams.apply {
            height = LinearLayout.LayoutParams.WRAP_CONTENT
        }
        replyScroll.post {
            val maxH = dp(210)
            if (replyScroll.height > maxH) {
                replyScroll.layoutParams = replyScroll.layoutParams.apply {
                    height = maxH
                }
            }
        }
    }

    private fun toggleMic() {
        if (isListening) {
            stopVosk()
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            showReply("Activa el permiso de micrófono dentro de Orbit primero.")
            return
        }

        val modelDir = File(context.filesDir, "vosk-model-small-es-0.42")
        val checkFile = File(modelDir, "conf/model.conf")
        if (!checkFile.exists()) {
            showReply("Abre la app Orbit unos segundos para terminar de preparar la voz.")
            return
        }

        hideKeyboard()
        statusLabel.text = "Iniciando voz..."
        orbView.setMood(OrbitOrbView.MOOD_CURIOUS)

        executor.execute {
            try {
                val modelClass = Class.forName("org.vosk.Model")
                val recClass = Class.forName("org.vosk.Recognizer")
                val serviceClass = Class.forName("org.vosk.android.SpeechService")
                val listenerClass = Class.forName("org.vosk.android.RecognitionListener")

                val model = modelClass.getConstructor(String::class.java)
                    .newInstance(modelDir.absolutePath)
                val recognizer = recClass.getConstructor(modelClass, Float::class.javaPrimitiveType)
                    .newInstance(model, 16000f)
                val service = serviceClass.getConstructor(recClass, Float::class.javaPrimitiveType)
                    .newInstance(recognizer, 16000f)

                val listener = Proxy.newProxyInstance(
                    listenerClass.classLoader,
                    arrayOf(listenerClass)
                ) { _, method, args ->
                    when (method.name) {
                        "hashCode" -> 0
                        "equals" -> false
                        "toString" -> "VoskSessionListener"
                        "onPartialResult" -> {
                            val raw = args?.firstOrNull()?.toString() ?: ""
                            val partial = try {
                                JSONObject(raw).optString("partial").trim()
                            } catch (_: Exception) { "" }
                            if (partial.isNotEmpty() && isListening) {
                                mainHandler.post {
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
                            if (text.isNotEmpty() && isListening) {
                                mainHandler.post {
                                    stopVosk()
                                    inputField.setText(text)
                                    inputField.setSelection(text.length)
                                    sendMessage()
                                }
                            }
                            null
                        }
                        "onError", "onTimeout" -> {
                            mainHandler.post { stopVosk() }
                            null
                        }
                        else -> null
                    }
                }

                voskSpeechService = service
                serviceClass.getMethod("startListening", listenerClass).invoke(service, listener)

                mainHandler.post {
                    isListening = true
                    micBtn.iconColor = Color.parseColor("#4CE0D2")
                    micBtn.invalidate()
                    statusLabel.text = "Escuchando..."
                    startBorderPulse("#4CE0D2")
                }
            } catch (_: Exception) {
                mainHandler.post {
                    stopVosk()
                    statusLabel.text = "Voz no disponible"
                    orbView.setMood(OrbitOrbView.MOOD_SAD)
                }
            }
        }
    }

    private fun stopVosk() {
        isListening = false
        micBtn.iconColor = Color.parseColor("#8C8E9E")
        micBtn.invalidate()
        if (!isBusy) {
            stopBorderPulse()
            statusLabel.text = "Listo para ayudar"
            orbView.setMood(OrbitOrbView.MOOD_NEUTRAL)
        }
        val service = voskSpeechService
        voskSpeechService = null
        if (service != null) {
            executor.execute {
                try {
                    service.javaClass.getMethod("stop").invoke(service)
                    service.javaClass.getMethod("shutdown").invoke(service)
                } catch (_: Exception) {}
            }
        }
    }

    override fun onHandleAssist(state: AssistState) {
        super.onHandleAssist(state)
        val structure = state.assistStructure ?: return
        val sb = StringBuilder()
        for (i in 0 until structure.windowNodeCount) {
            extractNodeText(structure.getWindowNodeAt(i).rootViewNode, sb, 0)
            if (sb.length >= 1600) break
        }
        val captured = sb.toString().trim()
        mainHandler.post {
            screenContext = if (captured.length > 1600) captured.substring(0, 1600) else captured
            if (screenContext.isNotEmpty()) {
                useScreenContext = true
                updateScreenChipStyle()
                screenChip.visibility = View.VISIBLE
            } else {
                screenChip.visibility = View.GONE
            }
        }
    }

    private fun extractNodeText(
        node: AssistStructure.ViewNode?,
        sb: StringBuilder,
        depth: Int
    ) {
        if (node == null || depth > 18 || sb.length >= 1600) return
        val txt = node.text?.toString()?.trim()
        if (!txt.isNullOrEmpty()) {
            if (sb.isNotEmpty()) sb.append('\n')
            sb.append(txt)
        }
        for (i in 0 until node.childCount) {
            if (sb.length >= 1600) break
            extractNodeText(node.getChildAt(i), sb, depth + 1)
        }
    }

    private fun hideKeyboard() {
        val imm = context.getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager
        imm?.hideSoftInputFromWindow(inputField.windowToken, 0)
        inputField.clearFocus()
    }

    private fun openMainApp() {
        stopVosk()
        hideKeyboard()
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
        hide()
    }

    private fun closeSession() {
        stopVosk()
        hideKeyboard()
        hide()
    }

    override fun onBackPressed() {
        if (inputField.hasFocus()) {
            hideKeyboard()
            return
        }
        closeSession()
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        window?.window?.apply {
            setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
            clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        }
        orbView.resume()
        cardContainer.translationY = dpf(30f)
        cardContainer.alpha = 0f
        cardContainer.animate()
            .translationY(0f)
            .alpha(1f)
            .setDuration(180)
            .setInterpolator(DecelerateInterpolator())
            .start()
    }

    override fun onHide() {
        super.onHide()
        stopVosk()
        stopBorderPulse()
        orbView.pause()
        screenContext = ""
        screenChip.visibility = View.GONE
    }

    override fun onDestroy() {
        stopVosk()
        stopBorderPulse()
        orbView.pause()
        executor.shutdownNow()
        super.onDestroy()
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
        private val blinkHandler = Handler(Looper.getMainLooper())
        private var isActive = false

        private val haloPaint = Paint(Paint.ANTI_ALIAS_FLAG)
        private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
        }
        private val headPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
        }
        private val visorPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#0B0B10")
        }
        private val eyePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
        }
        private val browPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }

        private val rect = RectF()
        private var animator: ValueAnimator? = null

        private val blinkRunnable = object : Runnable {
            override fun run() {
                if (!isActive) return
                isBlinking = true
                invalidate()
                blinkHandler.postDelayed({
                    isBlinking = false
                    invalidate()
                    if (isActive) {
                        blinkHandler.postDelayed(this, 3600)
                    }
                }, 140)
            }
        }

        fun setMood(newMood: Int) {
            mood = newMood
            updateAnimationState()
            invalidate()
        }

        fun poke() {
            mood = MOOD_HAPPY
            updateAnimationState()
            invalidate()
            blinkHandler.postDelayed({
                if (mood == MOOD_HAPPY) {
                    mood = MOOD_NEUTRAL
                    updateAnimationState()
                    invalidate()
                }
            }, 900)
        }

        private fun updateAnimationState() {
            val needsLoop = isActive && (mood == MOOD_THINK || mood == MOOD_CURIOUS)
            if (needsLoop) {
                if (animator?.isRunning != true) {
                    animator = ValueAnimator.ofFloat(0f, 100f).apply {
                        duration = 100000
                        repeatCount = ValueAnimator.INFINITE
                        var lastTime = System.nanoTime()
                        addUpdateListener {
                            val now = System.nanoTime()
                            val dt = ((now - lastTime) / 1_000_000_000f).coerceIn(0f, 0.05f)
                            lastTime = now
                            phase += dt
                            invalidate()
                        }
                        start()
                    }
                }
            } else {
                animator?.cancel()
                animator = null
            }
        }

        fun resume() {
            isActive = true
            blinkHandler.removeCallbacksAndMessages(null)
            blinkHandler.postDelayed(blinkRunnable, 2200)
            updateAnimationState()
            invalidate()
        }

        fun pause() {
            isActive = false
            blinkHandler.removeCallbacksAndMessages(null)
            animator?.cancel()
            animator = null
        }

        override fun onDraw(canvas: Canvas) {
            super.onDraw(canvas)
            val w = width.toFloat()
            val h = height.toFloat()
            if (w <= 0f || h <= 0f) return

            val cx = w / 2f
            val bob = if (mood == MOOD_THINK || mood == MOOD_CURIOUS) {
                sin(phase * 3f) * h * 0.03f
            } else {
                0f
            }
            val cy = h / 2f + bob
            val r = minOf(w, h) * 0.37f

            if (mood == MOOD_THINK || mood == MOOD_CURIOUS) {
                val glowColor = if (mood == MOOD_THINK) {
                    Color.parseColor("#667C6BFF")
                } else {
                    Color.parseColor("#664CE0D2")
                }
                haloPaint.shader = LinearGradient(
                    cx - r, cy - r, cx + r, cy + r,
                    glowColor, Color.TRANSPARENT, Shader.TileMode.CLAMP
                )
                canvas.drawCircle(cx, cy, r * 1.28f, haloPaint)

                ringPaint.color = if (mood == MOOD_THINK) {
                    Color.parseColor("#9B8CFF")
                } else {
                    Color.parseColor("#4CE0D2")
                }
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
                MOOD_CURIOUS -> Color.parseColor("#7CF2E6")
                MOOD_THINK -> Color.parseColor("#C7BFFF")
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

        var iconColor: Int = Color.parseColor("#8C8E9E")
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
