package com.agrimind.agrimind_v2

import android.Manifest
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

class MainActivity : FlutterActivity() {
    private val methodChannelName = "com.agrimind/live_mic"
    private val eventChannelName = "com.agrimind/live_mic_frames"
    private var eventSink: EventChannel.EventSink? = null
    @Volatile
    private var recording = false
    private var workerThread: Thread? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventChannelName)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                    stopMicCapture()
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        if (ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.RECORD_AUDIO
                            ) != PackageManager.PERMISSION_GRANTED
                        ) {
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.RECORD_AUDIO),
                                7101
                            )
                            result.success("permission_requested")
                        } else {
                            val ok = startMicCapture()
                            result.success(if (ok) "started" else "mic_unavailable")
                        }
                    }
                    "stop" -> {
                        stopMicCapture()
                        result.success("stopped")
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startMicCapture(): Boolean {
        if (recording) return true
        val sampleRate = 16000
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT
        )
        if (minBuf <= 0) return false
        val recorder = AudioRecord(
            MediaRecorder.AudioSource.MIC,
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            maxOf(minBuf * 2, 16000)
        )
        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            return false
        }
        recording = true
        recorder.startRecording()
        workerThread = Thread {
            val readBuf = ByteArray(4096)
            val chunkOut = ByteArrayOutputStream()
            val targetPcmBytes = 16000 * 2 // ~1.0s mono 16kHz 16-bit
            try {
                while (recording) {
                    val read = recorder.read(readBuf, 0, readBuf.size)
                    if (read > 0) {
                        chunkOut.write(readBuf, 0, read)
                        if (chunkOut.size() >= targetPcmBytes) {
                            val wav = wrapPcmAsWav(chunkOut.toByteArray(), sampleRate)
                            chunkOut.reset()
                            runOnUiThread { eventSink?.success(wav) }
                        }
                    }
                }
                if (chunkOut.size() > 1600) {
                    val wav = wrapPcmAsWav(chunkOut.toByteArray(), sampleRate)
                    runOnUiThread { eventSink?.success(wav) }
                }
            } catch (_: Throwable) {
            } finally {
                try {
                    recorder.stop()
                } catch (_: Throwable) {
                }
                recorder.release()
            }
        }.apply {
            isDaemon = true
            start()
        }
        return true
    }

    private fun stopMicCapture() {
        recording = false
        workerThread = null
    }

    private fun wrapPcmAsWav(pcm: ByteArray, sampleRate: Int): ByteArray {
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray(Charsets.US_ASCII))
        header.putInt(36 + pcm.size)
        header.put("WAVE".toByteArray(Charsets.US_ASCII))
        header.put("fmt ".toByteArray(Charsets.US_ASCII))
        header.putInt(16)
        header.putShort(1.toShort()) // PCM
        header.putShort(1.toShort()) // Mono
        header.putInt(sampleRate)
        header.putInt(sampleRate * 2)
        header.putShort(2.toShort())
        header.putShort(16.toShort())
        header.put("data".toByteArray(Charsets.US_ASCII))
        header.putInt(pcm.size)
        return header.array() + pcm
    }

    override fun onDestroy() {
        stopMicCapture()
        super.onDestroy()
    }
}
