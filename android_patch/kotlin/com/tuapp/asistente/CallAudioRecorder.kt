package com.tuapp.asistente

import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import kotlin.math.log10
import kotlin.math.sqrt

object CallAudioRecorder {
    private var recorder: AudioRecord? = null
    private var aec: AcousticEchoCanceler? = null
    private var ns: NoiseSuppressor? = null
    private var recordingThread: Thread? = null
    @Volatile private var isRecording = false
    @Volatile private var currentDb = -160.0
    private var rawFile: File? = null
    private var wavFile: File? = null

    fun register(messenger: BinaryMessenger, cacheDir: File) {
        MethodChannel(messenger, "orbit/call_audio").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val ok = startRecording(cacheDir)
                    result.success(ok)
                }
                "amplitude" -> {
                    result.success(currentDb)
                }
                "stop" -> {
                    val deleteFile = call.argument<Boolean>("delete") ?: false
                    val path = stopRecording(deleteFile)
                    result.success(path)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startRecording(cacheDir: File): Boolean {
        stopRecording(true)
        val sampleRate = 16000
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        if (minBuf <= 0) return false
        val bufferSize = maxOf(minBuf * 2, 4096)

        val audioRecord = AudioRecord(
            MediaRecorder.AudioSource.VOICE_COMMUNICATION,
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            bufferSize
        )
        if (audioRecord.state != AudioRecord.STATE_INITIALIZED) {
            audioRecord.release()
            return false
        }

        if (AcousticEchoCanceler.isAvailable()) {
            aec = AcousticEchoCanceler.create(audioRecord.audioSessionId)?.apply { enabled = true }
        }
        if (NoiseSuppressor.isAvailable()) {
            ns = NoiseSuppressor.create(audioRecord.audioSessionId)?.apply { enabled = true }
        }

        val ts = System.currentTimeMillis()
        val pcm = File(cacheDir, "orbit_call_$ts.pcm")
        val wav = File(cacheDir, "orbit_call_$ts.wav")
        rawFile = pcm
        wavFile = wav
        recorder = audioRecord
        currentDb = -160.0
        isRecording = true
        audioRecord.startRecording()

        recordingThread = Thread {
            val data = ShortArray(bufferSize / 2)
            val bytes = ByteArray(bufferSize)
            FileOutputStream(pcm).use { fos ->
                while (isRecording) {
                    val read = audioRecord.read(data, 0, data.size)
                    if (read > 0) {
                        var sum = 0.0
                        for (i in 0 until read) {
                            val s = data[i].toInt()
                            sum += s * s.toDouble()
                            bytes[i * 2] = (s and 0xFF).toByte()
                            bytes[i * 2 + 1] = ((s shr 8) and 0xFF).toByte()
                        }
                        fos.write(bytes, 0, read * 2)
                        val rms = sqrt(sum / read) / 32768.0
                        currentDb = if (rms > 1e-6) 20.0 * log10(rms) else -160.0
                    }
                }
            }
        }.apply { start() }

        return true
    }

    private fun stopRecording(deleteFile: Boolean): String? {
        isRecording = false
        try {
            recordingThread?.join(500)
        } catch (_: Exception) {}
        recordingThread = null

        try {
            recorder?.stop()
        } catch (_: Exception) {}
        try {
            recorder?.release()
        } catch (_: Exception) {}
        recorder = null

        try { aec?.release() } catch (_: Exception) {}
        try { ns?.release() } catch (_: Exception) {}
        aec = null
        ns = null
        currentDb = -160.0

        val pcm = rawFile
        val wav = wavFile
        rawFile = null
        wavFile = null

        if (pcm == null || !pcm.exists()) return null
        if (deleteFile || wav == null) {
            pcm.delete()
            return null
        }

        writeWav(pcm, wav, 16000)
        pcm.delete()
        return wav.absolutePath
    }

    private fun writeWav(pcmFile: File, wavFile: File, sampleRate: Int) {
        val pcmLen = pcmFile.length().toInt()
        val totalLen = pcmLen + 36
        val byteRate = sampleRate * 2
        val header = ByteArray(44)

        header[0] = 'R'.code.toByte()
        header[1] = 'I'.code.toByte()
        header[2] = 'F'.code.toByte()
        header[3] = 'F'.code.toByte()
        header[4] = (totalLen and 0xFF).toByte()
        header[5] = ((totalLen shr 8) and 0xFF).toByte()
        header[6] = ((totalLen shr 16) and 0xFF).toByte()
        header[7] = ((totalLen shr 24) and 0xFF).toByte()
        header[8] = 'W'.code.toByte()
        header[9] = 'A'.code.toByte()
        header[10] = 'V'.code.toByte()
        header[11] = 'E'.code.toByte()
        header[12] = 'f'.code.toByte()
        header[13] = 'm'.code.toByte()
        header[14] = 't'.code.toByte()
        header[15] = ' '.code.toByte()
        header[16] = 16
        header[20] = 1
        header[22] = 1
        header[24] = (sampleRate and 0xFF).toByte()
        header[25] = ((sampleRate shr 8) and 0xFF).toByte()
        header[26] = ((sampleRate shr 16) and 0xFF).toByte()
        header[27] = ((sampleRate shr 24) and 0xFF).toByte()
        header[28] = (byteRate and 0xFF).toByte()
        header[29] = ((byteRate shr 8) and 0xFF).toByte()
        header[30] = ((byteRate shr 16) and 0xFF).toByte()
        header[31] = ((byteRate shr 24) and 0xFF).toByte()
        header[32] = 2
        header[34] = 16
        header[36] = 'd'.code.toByte()
        header[37] = 'a'.code.toByte()
        header[38] = 't'.code.toByte()
        header[39] = 'a'.code.toByte()
        header[40] = (pcmLen and 0xFF).toByte()
        header[41] = ((pcmLen shr 8) and 0xFF).toByte()
        header[42] = ((pcmLen shr 16) and 0xFF).toByte()
        header[43] = ((pcmLen shr 24) and 0xFF).toByte()

        FileOutputStream(wavFile).use { out ->
            out.write(header)
            FileInputStream(pcmFile).use { input ->
                val buf = ByteArray(4096)
                var read = input.read(buf)
                while (read != -1) {
                    out.write(buf, 0, read)
                    read = input.read(buf)
                }
            }
        }
    }
}
