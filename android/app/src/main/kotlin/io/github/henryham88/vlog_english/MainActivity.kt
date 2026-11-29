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

class MainActivity : FlutterActivity() {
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
                        try {
                            extractAudio(src, dest)
                            result.success(dest)
                        } catch (e: Exception) {
                            result.error("extract", e.message ?: e.toString(), null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun extractAudio(src: String, dest: String) {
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
            val out = File(dest)
            out.parentFile?.mkdirs()
            if (out.exists()) out.delete()
            val muxer = MediaMuxer(dest, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            try {
                val destTrack = muxer.addTrack(format)
                muxer.start()
                val buffer = ByteBuffer.allocate(1 shl 20)
                val info = MediaCodec.BufferInfo()
                while (true) {
                    val sz = extractor.readSampleData(buffer, 0)
                    if (sz < 0) break
                    info.offset = 0
                    info.size = sz
                    info.presentationTimeUs = extractor.sampleTime.coerceAtLeast(0)
                    info.flags = extractor.sampleFlags
                    muxer.writeSampleData(destTrack, buffer, info)
                    extractor.advance()
                }
                muxer.stop()
            } finally {
                runCatching { muxer.release() }
            }
        } finally {
            extractor.release()
        }
    }
}
