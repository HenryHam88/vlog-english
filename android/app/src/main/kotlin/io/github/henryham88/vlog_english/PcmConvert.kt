package io.github.henryham88.vlog_english

/**
 * Pure helpers that turn decoder output (any channel count, any sample rate,
 * 16-bit or float) into 16 kHz mono 16-bit PCM. No Android classes here so the
 * algorithm is unit-testable on the JVM.
 */
class PcmConvert(private val inRate: Int, private val inChannels: Int, private val isFloat: Boolean) {
    companion object {
        const val OUT_RATE = 16000
    }

    private var pos = 0.0 // position of next output sample in input-frame units
    private var carry = 0.0 // last mono sample of previous chunk
    private var haveCarry = false
    private var consumed = 0L // input frames consumed before this chunk
    private val step = inRate.toDouble() / OUT_RATE
    private var lowpass = 0.0

    /** Feeds one decoder buffer (little-endian bytes); returns converted samples. */
    fun feed(data: ByteArray, length: Int): ShortArray {
        val bytesPer = if (isFloat) 4 else 2
        val frames = length / (bytesPer * inChannels)
        if (frames <= 0) return ShortArray(0)
        val mono = DoubleArray(frames)
        var o = 0
        for (f in 0 until frames) {
            var acc = 0.0
            for (c in 0 until inChannels) {
                if (isFloat) {
                    val bits = (data[o].toInt() and 0xff) or ((data[o + 1].toInt() and 0xff) shl 8) or
                        ((data[o + 2].toInt() and 0xff) shl 16) or ((data[o + 3].toInt() and 0xff) shl 24)
                    acc += java.lang.Float.intBitsToFloat(bits).toDouble()
                    o += 4
                } else {
                    val v = (data[o].toInt() and 0xff) or (data[o + 1].toInt() shl 8)
                    acc += v / 32768.0
                    o += 2
                }
            }
            mono[f] = acc / inChannels
        }
        // Box-filter anti-aliasing when downsampling (e.g. 44.1/48 kHz -> 16 kHz).
        val filtered = if (step > 1.0) {
            val w = Math.max(1, Math.round(step).toInt())
            DoubleArray(frames) { i ->
                var s = 0.0
                var n = 0
                for (k in 0 until w) {
                    val j = i - k
                    if (j >= 0) { s += mono[j]; n++ } else if (haveCarry) { s += carry; n++ }
                }
                if (n == 0) mono[i] else s / n
            }
        } else mono
        val out = ArrayList<Short>((frames / step).toInt() + 2)
        // Output sample at absolute input position `pos`; interpolate between frames.
        while (true) {
            val rel = pos - consumed
            val i0 = Math.floor(rel).toInt()
            if (i0 + 1 >= frames) break
            val a = if (i0 < 0) (if (haveCarry) carry else filtered[0]) else filtered[i0]
            val b = filtered[i0 + 1]
            val frac = rel - Math.floor(rel)
            val v = a + (b - a) * frac
            out.add(clip(v))
            pos += step
        }
        carry = filtered[frames - 1]
        haveCarry = true
        consumed += frames
        val arr = ShortArray(out.size)
        for (i in arr.indices) arr[i] = out[i]
        return arr
    }

    private fun clip(v: Double): Short {
        val s = Math.round(v * 32767.0)
        return (if (s > 32767) 32767 else if (s < -32768) -32768 else s).toInt().toShort()
    }
}
