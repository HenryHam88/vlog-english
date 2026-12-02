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
                    "decodeToWav" -> {
                        val src = call.argument<String>("src")
                        val dest = call.argument<String>("dest")
                        if (src.isNullOrBlank() || dest.isNullOrBlank()) {
                            result.error("arg", "src and dest required", null)
                            return@setMethodCallHandler
                        }
                        io.execute {
                            try {
                                val ms = decodeToWav(src, dest)
                                runOnUiThread { result.success(ms) }
                            } catch (e: Throwable) {
                                runOnUiThread {
                                    result.error("decode", e.message ?: "无法解码音轨。", null)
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

    /**
     * Decodes the first audio track of [src] (m4a/mp4/webm/...) to a 16 kHz mono
     * 16-bit WAV at [dest] using MediaCodec. Returns the decoded duration in ms.
     */
    private fun decodeToWav(src: String, dest: String): Int {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        var raf: java.io.RandomAccessFile? = null
        try {
            extractor.setDataSource(src)
            var track = -1
            var format: MediaFormat? = null
            for (i in 0 until extractor.trackCount) {
                val f = extractor.getTrackFormat(i)
                if ((f.getString(MediaFormat.KEY_MIME) ?: "").startsWith("audio/")) {
                    track = i; format = f; break
                }
            }
            if (track < 0 || format == null) {
                throw IllegalStateException("这段视频没有音轨，无法用于语音识别。")
            }
            extractor.selectTrack(track)
            val mime = format.getString(MediaFormat.KEY_MIME)!!
            codec = MediaCodec.createDecoderByType(mime)
            codec.configure(format, null, null, 0)
            codec.start()

            val out = File(dest)
            out.parentFile?.mkdirs()
            if (out.exists()) out.delete()
            raf = java.io.RandomAccessFile(out, "rw")
            raf.write(ByteArray(44))
            var written = 0L

            var conv: PcmConvert? = PcmConvert(
                format.getIntegerOrNull(MediaFormat.KEY_SAMPLE_RATE) ?: 44100,
                format.getIntegerOrNull(MediaFormat.KEY_CHANNEL_COUNT) ?: 2,
                false,
            )
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var outputDone = false
            var idleSince = System.currentTimeMillis()
            var scratch = ByteArray(1 shl 16)
            while (!outputDone) {
                var progressed = false
                if (!inputDone) {
                    val inIdx = codec.dequeueInputBuffer(10_000)
                    if (inIdx >= 0) {
                        val buf = codec.getInputBuffer(inIdx)!!
                        val sz = extractor.readSampleData(buf, 0)
                        if (sz < 0) {
                            codec.queueInputBuffer(inIdx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(inIdx, 0, sz, extractor.sampleTime.coerceAtLeast(0), 0)
                            extractor.advance()
                        }
                        progressed = true
                    }
                }
                val outIdx = codec.dequeueOutputBuffer(info, 10_000)
                when {
                    outIdx >= 0 -> {
                        progressed = true
                        if (info.size > 0) {
                            val ob = codec.getOutputBuffer(outIdx)!!
                            ob.position(info.offset)
                            ob.limit(info.offset + info.size)
                            if (scratch.size < info.size) scratch = ByteArray(info.size)
                            ob.get(scratch, 0, info.size)
                            val pcm = conv!!.feed(scratch, info.size)
                            if (pcm.isNotEmpty()) {
                                val bytes = ByteArray(pcm.size * 2)
                                for (i in pcm.indices) {
                                    bytes[2 * i] = (pcm[i].toInt() and 0xff).toByte()
                                    bytes[2 * i + 1] = ((pcm[i].toInt() shr 8) and 0xff).toByte()
                                }
                                raf.write(bytes)
                                written += bytes.size
                            }
                        }
                        codec.releaseOutputBuffer(outIdx, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outputDone = true
                    }
                    outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                        progressed = true
                        val of = codec.outputFormat
                        val enc = of.getIntegerOrNull("pcm-encoding") ?: 2 // ENCODING_PCM_16BIT
                        conv = PcmConvert(
                            of.getIntegerOrNull(MediaFormat.KEY_SAMPLE_RATE) ?: 44100,
                            of.getIntegerOrNull(MediaFormat.KEY_CHANNEL_COUNT) ?: 2,
                            enc == 4, // ENCODING_PCM_FLOAT
                        )
                    }
                }
                val now = System.currentTimeMillis()
                if (progressed) idleSince = now
                else if (now - idleSince > 30_000) throw IllegalStateException("解码音轨超时（30 秒没有进展）。")
            }
            if (written < 3200) throw IllegalStateException("音轨解码后几乎是空的（${written} 字节）。")
            // Patch the WAV header.
            val h = java.nio.ByteBuffer.allocate(44).order(java.nio.ByteOrder.LITTLE_ENDIAN)
            h.put("RIFF".toByteArray()); h.putInt((36 + written).toInt()); h.put("WAVE".toByteArray())
            h.put("fmt ".toByteArray()); h.putInt(16); h.putShort(1); h.putShort(1)
            h.putInt(PcmConvert.OUT_RATE); h.putInt(PcmConvert.OUT_RATE * 2); h.putShort(2); h.putShort(16)
            h.put("data".toByteArray()); h.putInt(written.toInt())
            raf.seek(0)
            raf.write(h.array())
            return (written / 2 * 1000 / PcmConvert.OUT_RATE).toInt()
        } finally {
            runCatching { raf?.close() }
            runCatching { codec?.stop() }
            runCatching { codec?.release() }
            extractor.release()
        }
    }

    private fun MediaFormat.getIntegerOrNull(key: String): Int? =
        if (containsKey(key)) getInteger(key) else null
}
