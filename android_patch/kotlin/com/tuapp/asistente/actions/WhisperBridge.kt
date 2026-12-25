package com.tuapp.asistente.actions

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.min
import kotlin.math.sqrt

class WhisperBridge : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    companion object {
        init {
            System.loadLibrary("orbit_whisper")
        }
        private const val SAMPLE_RATE = 16000
        private const val MAX_SECONDS = 45
        private const val SPEECH_THRESHOLD = 0.018
        private const val SILENCE_END_MS = 1300L
        private const val NO_SPEECH_TIMEOUT_MS = 6500L
        private const val MIN_SAMPLES = 3200
    }

    private external fun nativeLoadModel(path: String): Long
    private external fun nativeTranscribe(ptr: Long, pcm: FloatArray, lang: String, nThreads: Int): String
    private external fun nativeFree(ptr: Long)

    @Volatile private var ctxPtr: Long = 0L
    @Volatile private var loadedModelPath: String = ""
    private var sink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val loadExecutor = Executors.newSingleThreadExecutor()
    private val recordExecutor = Executors.newSingleThreadExecutor()
    private val recording = AtomicBoolean(false)
    private val transcribing = AtomicBoolean(false)
    @Volatile private var cancelRequested = false

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun emit(
        type: String,
        text: String = "",
        error: String = "",
        amplitude: Double? = null
    ) {
        val map = hashMapOf<String, Any>("type" to type)
        if (text.isNotEmpty()) map["text"] = text
        if (error.isNotEmpty()) map["error"] = error
        if (amplitude != null) map["amplitude"] = amplitude
        mainHandler.post { sink?.success(map) }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "loadModel" -> {
                val path = call.argument<String>("path").orEmpty()
                if (path.isEmpty() || !File(path).exists()) {
                    result.success(false)
                    return
                }
                if (ctxPtr != 0L && loadedModelPath == path) {
                    result.success(true)
                    return
                }
                loadExecutor.execute {
                    val ok = synchronized(this) {
                        if (ctxPtr != 0L) {
                            nativeFree(ctxPtr)
                            ctxPtr = 0L
                            loadedModelPath = ""
                        }
                        val ptr = nativeLoadModel(path)
                        if (ptr != 0L) {
                            ctxPtr = ptr
                            loadedModelPath = path
                            true
                        } else {
                            false
                        }
                    }
                    mainHandler.post { result.success(ok) }
                }
            }
            "startListening" -> {
                val lang = call.argument<String>("language") ?: "auto"
                val pushToTalk = call.argument<Boolean>("pushToTalk") ?: true
                if (ctxPtr == 0L) {
                    result.success(false)
                    return
                }
                if (recording.get()) {
                    result.success(true)
                    return
                }
                cancelRequested = false
                recording.set(true)
                result.success(true)
                recordExecutor.execute { recordAndTranscribe(lang, pushToTalk) }
            }
            "stopListening" -> {
                cancelRequested = false
                recording.set(false)
                result.success(true)
            }
            "cancelListening" -> {
                cancelRequested = true
                recording.set(false)
                result.success(true)
            }
            "unload" -> {
                cancelRequested = true
                recording.set(false)
                loadExecutor.execute {
                    synchronized(this) {
                        if (ctxPtr != 0L) {
                            nativeFree(ctxPtr)
                            ctxPtr = 0L
                            loadedModelPath = ""
                        }
                    }
                }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    @SuppressLint("MissingPermission")
    private fun recordAndTranscribe(lang: String, pushToTalk: Boolean) {
        val minBuf = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        if (minBuf <= 0) {
            recording.set(false)
            emit("error", error = "No se pudo iniciar el micrófono.")
            return
        }

        val bufferSize = maxOf(minBuf * 2, 4096)
        val recorder = try {
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufferSize
            )
        } catch (_: Exception) {
            recording.set(false)
            emit("error", error = "No se pudo abrir el micrófono.")
            return
        }

        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            recording.set(false)
            emit("error", error = "El micrófono no está disponible.")
            return
        }

        val maxSamples = SAMPLE_RATE * MAX_SECONDS
        val pcmBuffer = FloatArray(maxSamples)
        var totalSamples = 0
        val readBuf = ShortArray(1600)
        val startTime = System.currentTimeMillis()
        var speechDetected = false
        var lastSpeechTime = startTime
        var lastAmpEmit = 0L

        try {
            recorder.startRecording()
            emit("status", text = "listening")

            while (recording.get() && totalSamples < maxSamples) {
                val read = recorder.read(readBuf, 0, readBuf.size)
                if (read <= 0) continue

                var sumSq = 0.0
                val copyCount = minOf(read, maxSamples - totalSamples)
                for (i in 0 until copyCount) {
                    val sample = readBuf[i] / 32768.0f
                    pcmBuffer[totalSamples + i] = sample
                    sumSq += sample * sample
                }
                totalSamples += copyCount

                val rms = sqrt(sumSq / copyCount)
                val now = System.currentTimeMillis()

                if (now - lastAmpEmit >= 80L) {
                    lastAmpEmit = now
                    val normalized = min(1.0, rms * 8.0)
                    emit("amplitude", amplitude = normalized)
                }

                if (rms >= SPEECH_THRESHOLD) {
                    speechDetected = true
                    lastSpeechTime = now
                } else if (!pushToTalk) {
                    if (speechDetected && now - lastSpeechTime >= SILENCE_END_MS) {
                        break
                    } else if (!speechDetected && now - startTime >= NO_SPEECH_TIMEOUT_MS) {
                        break
                    }
                }
            }
        } catch (_: Exception) {
        } finally {
            recording.set(false)
            try {
                recorder.stop()
            } catch (_: Exception) {
            }
            recorder.release()
        }

        if (cancelRequested || totalSamples < MIN_SAMPLES || (!pushToTalk && !speechDetected)) {
            emit("final", text = "")
            return
        }

        emit("status", text = "transcribing")
        if (!transcribing.compareAndSet(false, true)) {
            emit("final", text = "")
            return
        }

        try {
            val audio = pcmBuffer.copyOf(totalSamples)
            val threads = maxOf(2, minOf(4, Runtime.getRuntime().availableProcessors() / 2))
            val raw = synchronized(this) {
                if (ctxPtr != 0L) nativeTranscribe(ctxPtr, audio, lang, threads) else ""
            }
            val cleaned = cleanTranscript(raw)
            emit("final", text = cleaned)
        } catch (e: Exception) {
            emit("error", error = e.message ?: "Error al transcribir audio.")
        } finally {
            transcribing.set(false)
        }
    }

    private fun cleanTranscript(raw: String): String {
        return raw
            .replace(Regex("\\[[^\\]]*\\]"), "")
            .replace(Regex("\\([^)]*\\)"), "")
            .replace(Regex("\\s+"), " ")
            .trim()
    }
}
