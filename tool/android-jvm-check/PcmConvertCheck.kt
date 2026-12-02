import io.github.henryham88.vlog_english.PcmConvert
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*

// JVM check of the on-device PCM conversion (the algorithm MediaCodec output goes through).
// Run: tool/android-jvm-check/run.sh

fun tone(rate: Int, ch: Int, seconds: Double, freq: Double, float: Boolean): ByteArray {
    val n = (rate * seconds).toInt()
    val bpf = if (float) 4 else 2
    val b = ByteBuffer.allocate(n * ch * bpf).order(ByteOrder.LITTLE_ENDIAN)
    for (i in 0 until n) {
        val v = 0.5 * sin(2 * PI * freq * i / rate)
        for (c in 0 until ch) {
            if (float) b.putFloat(v.toFloat()) else b.putShort((v * 32767).roundToInt().toShort())
        }
    }
    return b.array()
}

fun convert(data: ByteArray, rate: Int, ch: Int, float: Boolean, chunk: Int): ShortArray {
    val c = PcmConvert(rate, ch, float)
    val out = ArrayList<Short>()
    val bpf = (if (float) 4 else 2) * ch
    var o = 0
    while (o < data.size) {
        val len = min(chunk * bpf, data.size - o)
        val piece = data.copyOfRange(o, o + len)
        for (s in c.feed(piece, len)) out.add(s)
        o += len
    }
    return out.toShortArray()
}

fun freqOf(s: ShortArray): Double {
    var crossings = 0
    for (i in 1 until s.size) if (s[i - 1] < 0 && s[i] >= 0) crossings++
    return crossings / (s.size / 16000.0)
}

fun rms(s: ShortArray): Double = sqrt(s.fold(0.0) { a, v -> a + (v / 32768.0).pow(2) } / s.size)

var failed = 0
fun check(name: String, ok: Boolean, detail: String) {
    println((if (ok) "PASS " else "FAIL ") + name + " — " + detail)
    if (!ok) failed++
}

fun main() {
    for ((rate, ch, float) in listOf(
        Triple(44100, 2, false), Triple(48000, 2, false), Triple(16000, 1, false),
        Triple(22050, 1, false), Triple(24000, 2, true), Triple(8000, 1, false),
    )) {
        val data = tone(rate, ch, 5.0, 440.0, float)
        val a = convert(data, rate, ch, float, 1024)
        val b = convert(data, rate, ch, float, 777)
        val name = "${rate}Hz/${ch}ch/${if (float) "f32" else "s16"}"
        check("$name 时长", abs(a.size - 80000) <= 8, "${a.size} samples (expect 80000)")
        check("$name 频率 440Hz", abs(freqOf(a) - 440.0) < 5, "%.1f Hz".format(freqOf(a)))
        check("$name 幅度", abs(rms(a) - 0.5 / sqrt(2.0)) < 0.03, "rms %.3f".format(rms(a)))
        val n = min(a.size, b.size)
        var maxDiff = 0
        for (i in 0 until n) maxDiff = max(maxDiff, abs(a[i] - b[i]))
        check("$name 与分块大小无关", abs(a.size - b.size) <= 2 && maxDiff < 600, "len ${a.size}/${b.size}, max diff $maxDiff")
    }
    // high tone above new Nyquist must be attenuated when downsampling 48k -> 16k (anti-aliasing)
    val hi = tone(48000, 1, 2.0, 15000.0, false)
    val o = convert(hi, 48000, 1, false, 960)
    check("48k→16k 抗混叠（15 kHz 衰减）", rms(o) < 0.2, "rms %.3f (原 0.354)".format(rms(o)))
    if (failed > 0) { println("$failed FAILED"); System.exit(1) } else println("ALL PASS")
}
