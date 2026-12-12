package com.budong.budong_tongxue

import android.Manifest
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.SystemClock
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs

/** Captures one bounded PCM clip in memory for the private LAN transcription endpoint. */
internal class TeachingRecorder(private val activity: FlutterActivity) {
    companion object {
        const val PERMISSION_REQUEST = 4217
        private const val SAMPLE_RATE = 16000
        private const val PCM_LIMIT = SAMPLE_RATE * 2 * 60
    }

    private var pendingPermission: MethodChannel.Result? = null
    private var clip: Clip? = null

    fun start(result: MethodChannel.Result) {
        if (clip?.done?.count == 0L) clip = null
        if (pendingPermission != null || clip != null) {
            result.error("recording_busy", "已有录音正在处理。", null)
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            pendingPermission = result
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION_REQUEST)
            return
        }
        openMic(result)
    }

    fun permissionResult(granted: Boolean) {
        val result = pendingPermission ?: return
        pendingPermission = null
        if (granted) openMic(result)
        else result.error("recording_permission", "麦克风权限未授权。", null)
    }

    private fun openMic(result: MethodChannel.Result) {
        var mic: AudioRecord? = null
        try {
            val minimum = AudioRecord.getMinBufferSize(
                SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
            )
            check(minimum > 0)
            mic = AudioRecord(
                MediaRecorder.AudioSource.MIC, SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, maxOf(minimum * 2, 3200),
            )
            check(mic.state == AudioRecord.STATE_INITIALIZED)
            mic.startRecording()
            check(mic.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            val opened = Clip(mic)
            clip = opened
            Thread(opened::read, "teaching-mic").start()
            result.success(null)
        } catch (failure: RuntimeException) {
            clip = null
            mic?.release()
            result.error("recording_mic_unavailable", "无法打开麦克风。", null)
        }
    }

    fun status(): Map<String, Any?> {
        val current = clip
        return mapOf(
            "active" to (current?.running == true),
            "bytes" to (current?.size ?: 0),
            "level" to (current?.level ?: 0.0),
            "full" to (current?.full ?: false),
            "readError" to current?.readError,
        )
    }

    fun finish(result: MethodChannel.Result) {
        val current = clip
        if (current == null) {
            result.error("recording_missing", "当前没有可转写的录音。", null)
            return
        }
        if (current.finishing) {
            result.error("recording_busy", "这段录音正在结束。", null)
            return
        }
        current.finishing = true
        current.running = false
        Thread({
            val done = current.done.await(2, TimeUnit.SECONDS)
            val wav = if (done && current.size >= 6400) current.wav() else null
            activity.runOnUiThread {
                if (done && clip === current) clip = null
                when {
                    !done -> result.error("recording_timeout", "麦克风停止超时。", null)
                    wav != null -> result.success(wav)
                    current.readError != null -> result.error(
                        "recording_interrupted", "麦克风采集已中断，没有录到足够音频。", current.readError,
                    )
                    else -> result.error("recording_too_short", "录音过短，请说完一句再结束。", null)
                }
            }
        }, "teaching-mic-result").start()
    }

    fun cancel(result: MethodChannel.Result? = null) {
        pendingPermission?.error("recording_cancelled", "录音已取消。", null)
        pendingPermission = null
        val current = clip
        if (current == null) {
            result?.success(null)
            return
        }
        current.running = false
        Thread({
            val done = current.done.await(2, TimeUnit.SECONDS)
            activity.runOnUiThread {
                if (done && clip === current) clip = null
                if (done) result?.success(null)
                else result?.error("recording_timeout", "麦克风尚未释放，请稍后再试。", null)
            }
        }, "teaching-mic-cancel").start()
    }

    private class Clip(private val mic: AudioRecord) {
        private val pcm = ShortArray(PCM_LIMIT / 2)
        val done = CountDownLatch(1)
        @Volatile var running = true
        @Volatile var full = false
        @Volatile var level = 0.0
        var finishing = false
        @Volatile var readError: Int? = null
        @Volatile var size = 0
            private set

        fun read() {
            try {
                var lastRead = SystemClock.elapsedRealtime()
                while (running && size < PCM_LIMIT) {
                    val start = size / 2
                    val count = mic.read(
                        pcm, start, minOf(1600, pcm.size - start), AudioRecord.READ_NON_BLOCKING,
                    )
                    if (count < 0) {
                        readError = count
                        break
                    }
                    if (count == 0) {
                        if (SystemClock.elapsedRealtime() - lastRead >= 4000) {
                            readError = AudioRecord.ERROR
                            break
                        }
                        Thread.sleep(15)
                        continue
                    }
                    lastRead = SystemClock.elapsedRealtime()
                    size += count * 2
                    var peak = 0
                    for (sample in start until start + count) {
                        peak = maxOf(peak, abs(pcm[sample].toInt()))
                    }
                    level = (peak / 14000.0).coerceIn(0.0, 1.0)
                }
                full = size == PCM_LIMIT
            } catch (_: RuntimeException) {
                readError = AudioRecord.ERROR
            } finally {
                running = false
                try {
                    mic.stop()
                } catch (_: IllegalStateException) {
                    // The recording may have been interrupted by Android.
                } finally {
                    try {
                        mic.release()
                    } finally {
                        done.countDown()
                    }
                }
            }
        }

        fun wav(): ByteArray = ByteBuffer.allocate(44 + size).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray())
            putInt(36 + size)
            put("WAVEfmt ".toByteArray())
            putInt(16)
            putShort(1)
            putShort(1)
            putInt(SAMPLE_RATE)
            putInt(SAMPLE_RATE * 2)
            putShort(2)
            putShort(16)
            put("data".toByteArray())
            putInt(size)
            asShortBuffer().put(pcm, 0, size / 2)
        }.array()
    }
}
