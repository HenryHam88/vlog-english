package io.github.henryham88.vlog_english

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val io = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vlog_english/media")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "extractAudio" -> {
                        val src = call.argument<String>("src")
                        val dest = call.argument<String>("dest")
                        if (src.isNullOrBlank() || dest.isNullOrBlank()) {
                            result.error("arg", "src and dest required", null)
                            return@setMethodCallHandler
                        }
                        io.execute {
                            try {
                                extractAudio(src, dest, 0L, Long.MAX_VALUE)
                                runOnUiThread { result.success(dest) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("extract", e.message ?: "无法从视频中分离音轨。", null)
                                }
                            }
                        }
                    }
                    "sliceAudio" -> {
                        val src = call.argument<String>("src")
                        val dest = call.argument<String>("dest")
                        val startMs = call.argument<Number>("startMs")?.toLong() ?: 0L
                        val endMs = call.argument<Number>("endMs")?.toLong() ?: Long.MAX_VALUE
                        if (src.isNullOrBlank() || dest.isNullOrBlank()) {
                            result.error("arg", "src and dest required", null)
                            return@setMethodCallHandler
                        }
                        io.execute {
                            try {
                                extractAudio(src, dest, startMs, endMs)
                                runOnUiThread { result.success(dest) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error("slice", e.message ?: "无法按时间切开音轨。", null)
                                }
                            }
                        }
                    }
                    "audioDurationMs" -> {
                        val src = call.argument<String>("src")
                        if (src.isNullOrBlank()) {
                            result.error("arg", "src required", null)
                            return@setMethodCallHandler
                        }
                        io.execute {
                            try {
                                val ms = probeDurationMs(src)
                                runOnUiThread { result.success(ms) }
                            } catch (e: Exception) {
                                runOnUiThread { result.success(null) }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun probeDurationMs(src: String): Int {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(src)
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                if (!mime.startsWith("audio/")) continue
                if (f.containsKey(MediaFormat.KEY_DURATION)) {
                    val us = f.getLong(MediaFormat.KEY_DURATION)
                    if (us > 0) return (us / 1000L).toInt()
                }
            }
        } finally {
            extractor.release()
        }
        return 0
    }

    private fun extractAudio(src: String, dest: String, startMs: Long, endMs: Long) {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(src)
            var audioTrack = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
                if (mime.startsWith("audio/")) {
                    audioTrack = i
                    format = f
                    break
                }
            }
            if (audioTrack < 0 || format == null) {
                throw IllegalStateException("这段视频没有音轨，无法用于语音识别。")
            }
            extractor.selectTrack(audioTrack)
            val startUs = (startMs.coerceAtLeast(0) * 1000L)
            val endUs = if (endMs >= Long.MAX_VALUE / 1000) Long.MAX_VALUE else endMs * 1000L
            if (startUs > 0) {
                extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            }
            val out = File(dest)
            out.parentFile?.mkdirs()
            if (out.exists()) out.delete()
            val muxer = MediaMuxer(dest, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            try {
                val destTrack = muxer.addTrack(format)
                muxer.start()
                val buffer = ByteBuffer.allocate(1 shl 20)
                val info = MediaCodec.BufferInfo()
                var wrote = false
                var firstUs = -1L
                while (true) {
                    val sz = extractor.readSampleData(buffer, 0)
                    if (sz < 0) break
                    val time = extractor.sampleTime
                    if (time < 0) {
                        extractor.advance()
                        continue
                    }
                    if (time < startUs) {
                        extractor.advance()
                        continue
                    }
                    if (time >= endUs) break
                    if (firstUs < 0) firstUs = time
                    info.offset = 0
                    info.size = sz
                    info.presentationTimeUs = (time - firstUs).coerceAtLeast(0)
                    info.flags = extractor.sampleFlags
                    muxer.writeSampleData(destTrack, buffer, info)
                    wrote = true
                    extractor.advance()
                }
                muxer.stop()
                if (!wrote) {
                    throw IllegalStateException("这段时间范围内没有音频数据。")
                }
            } finally {
                runCatching { muxer.release() }
            }
        } finally {
            extractor.release()
        }
    }
}
