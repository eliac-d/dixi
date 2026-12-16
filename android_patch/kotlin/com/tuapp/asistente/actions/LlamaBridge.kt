package com.tuapp.asistente.actions

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class LlamaBridge : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private var sink: EventChannel.EventSink? = null
    private val handler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()

    @Volatile
    private var ctxPtr: Long = 0L

    @Volatile
    private var loadedPath: String? = null

    companion object {
        init {
            System.loadLibrary("orbit_llama")
        }
    }

    private external fun nativeLoadModel(path: String, nCtx: Int, nThreads: Int): Long
    private external fun nativeGenerate(
        ptr: Long,
        prompt: String,
        maxTokens: Int,
        temperature: Float,
        topP: Float
    )
    private external fun nativeStop(ptr: Long)
    private external fun nativeFree(ptr: Long)

    @Suppress("unused")
    fun onNativeToken(token: String) {
        handler.post {
            sink?.success(mapOf("type" to "token", "text" to token))
        }
    }

    @Suppress("unused")
    fun onNativeDone() {
        handler.post {
            sink?.success(mapOf("type" to "done"))
        }
    }

    @Suppress("unused")
    fun onNativeError(message: String) {
        handler.post {
            sink?.success(mapOf("type" to "error", "error" to message))
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isLoaded" -> result.success(ctxPtr != 0L)
            "loadedPath" -> result.success(loadedPath)
            "loadModel" -> {
                val path = call.argument<String>("path") ?: ""
                val nCtx = (call.argument<Int>("nCtx") ?: 1024).coerceIn(512, 2048)
                val nThreads = (call.argument<Int>("nThreads") ?: 2).coerceIn(1, 4)
                if (path.isEmpty()) {
                    result.error("BAD_ARGS", "path vacío", null)
                    return
                }
                executor.execute {
                    try {
                        if (ctxPtr != 0L) {
                            nativeStop(ctxPtr)
                            nativeFree(ctxPtr)
                            ctxPtr = 0L
                            loadedPath = null
                        }
                        val p = nativeLoadModel(path, nCtx, nThreads)
                        if (p == 0L) {
                            handler.post { result.error("LOAD_FAILED", "No se pudo cargar $path", null) }
                        } else {
                            ctxPtr = p
                            loadedPath = path
                            handler.post { result.success(true) }
                        }
                    } catch (e: Throwable) {
                        handler.post { result.error("LOAD_EXCEPTION", e.message ?: "Error cargando modelo", null) }
                    }
                }
            }
            "generate" -> {
                if (ctxPtr == 0L) {
                    result.error("NOT_LOADED", "Carga un modelo primero", null)
                    return
                }
                val prompt = call.argument<String>("prompt") ?: ""
                val maxTokens = (call.argument<Int>("maxTokens") ?: 128).coerceIn(1, 256)
                val temperature = call.argument<Double>("temperature")?.toFloat() ?: 0.7f
                val topP = call.argument<Double>("topP")?.toFloat() ?: 0.9f
                nativeStop(ctxPtr)
                result.success(true)
                executor.execute {
                    try {
                        nativeGenerate(ctxPtr, prompt, maxTokens, temperature, topP)
                    } catch (e: Throwable) {
                        onNativeError(e.message ?: "Memoria insuficiente en el modelo local")
                    }
                }
            }
            "stop" -> {
                if (ctxPtr != 0L) nativeStop(ctxPtr)
                result.success(true)
            }
            "unload" -> {
                executor.execute {
                    try {
                        if (ctxPtr != 0L) {
                            nativeStop(ctxPtr)
                            nativeFree(ctxPtr)
                            ctxPtr = 0L
                            loadedPath = null
                        }
                    } catch (_: Throwable) {
                    }
                    handler.post { result.success(true) }
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }
}