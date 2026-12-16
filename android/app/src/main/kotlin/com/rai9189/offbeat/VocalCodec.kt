package com.rai9189.offbeat

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * The "offbeat/decode" channel, as on Windows (windows/runner/decode.cpp),
 * for natural vocals (lib/services/natural_vocals_cache.dart):
 * - toWav({from, to}): decodes a song into a 16-bit .wav at its own rate
 *   and channels, and answers {channels, sampleRate};
 * - toM4a({from, to}): encodes a 16-bit .wav as AAC (.m4a).
 * Both stream through the files, so a whole song never sits in memory, and
 * run on a thread of their own.
 */
object VocalCodec {
    private const val TIMEOUT_US = 10_000L
    private const val BIT_RATE = 192_000
    private val main = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        val from = call.argument<String>("from")
        val to = call.argument<String>("to")
        if (from == null || to == null) {
            result.error("failed", "from and to are needed", null)
            return
        }
        val work: () -> Any? = when (call.method) {
            "toWav" -> { -> toWav(from, File(to)) }
            "toM4a" -> { -> toM4a(File(from), File(to)); null }
            else -> {
                result.notImplemented()
                return
            }
        }
        Thread {
            try {
                val answer = work()
                main.post { result.success(answer) }
            } catch (e: Exception) {
                File(to).delete()
                main.post { result.error("failed", e.message ?: e.toString(), null) }
            }
        }.start()
    }

    private fun toWav(source: String, target: File): Map<String, Int> {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        val out = RandomAccessFile(target, "rw")
        try {
            out.setLength(0)
            extractor.setDataSource(source)
            val track = (0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            }
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)

            decoder = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            decoder.configure(format, null, null, 0)
            decoder.start()

            out.write(wavHeader(channels, sampleRate, 0))
            var bytes = 0L
            var chunk = ByteArray(0)
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            while (true) {
                if (!inputDone) {
                    val index = decoder.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        val buffer = decoder.getInputBuffer(index)!!
                        val size = extractor.readSampleData(buffer, 0)
                        if (size < 0) {
                            decoder.queueInputBuffer(
                                index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val index = decoder.dequeueOutputBuffer(info, TIMEOUT_US)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    sampleRate = decoder.outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = decoder.outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                } else if (index >= 0) {
                    if (info.size > 0) {
                        if (chunk.size < info.size) chunk = ByteArray(info.size)
                        val buffer = decoder.getOutputBuffer(index)!!
                        buffer.position(info.offset)
                        buffer.get(chunk, 0, info.size)
                        out.write(chunk, 0, info.size)
                        bytes += info.size
                    }
                    decoder.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            if (bytes == 0L) throw IllegalArgumentException("No audio found")
            if (bytes > 0xFFFFFFFFL - 36) throw IllegalArgumentException("Song too long")
            // The rate and channels are only sure once decoding has begun.
            out.seek(0)
            out.write(wavHeader(channels, sampleRate, bytes))
            return mapOf("channels" to channels, "sampleRate" to sampleRate)
        } finally {
            out.close()
            decoder?.release()
            extractor.release()
        }
    }

    private fun wavHeader(channels: Int, sampleRate: Int, bytes: Long): ByteArray {
        val head = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        head.put("RIFF".toByteArray()).putInt((36 + bytes).toInt())
        head.put("WAVEfmt ".toByteArray()).putInt(16).putShort(1)
        head.putShort(channels.toShort()).putInt(sampleRate)
        head.putInt(sampleRate * channels * 2).putShort((channels * 2).toShort())
        head.putShort(16).put("data".toByteArray()).putInt(bytes.toInt())
        return head.array()
    }

    /** Reads the 16-bit .wav [source] (as offbeat_stretch.cpp writes it). */
    private class WavReader(source: File) {
        val input = FileInputStream(source)
        val channels: Int
        val sampleRate: Int
        var left: Long

        init {
            val head = ByteArray(12)
            readFully(head)
            if (String(head, 0, 4) != "RIFF" || String(head, 8, 4) != "WAVE") {
                throw IllegalArgumentException("Not a .wav")
            }
            var channels = 0
            var sampleRate = 0
            while (true) {
                val chunk = ByteArray(8)
                readFully(chunk)
                val size = ByteBuffer.wrap(chunk, 4, 4).order(ByteOrder.LITTLE_ENDIAN)
                    .int.toLong() and 0xFFFFFFFFL
                val name = String(chunk, 0, 4)
                if (name == "fmt ") {
                    val format = ByteArray(size.toInt())
                    readFully(format)
                    val b = ByteBuffer.wrap(format).order(ByteOrder.LITTLE_ENDIAN)
                    channels = b.getShort(2).toInt()
                    sampleRate = b.getInt(4)
                    if (b.getShort(14).toInt() != 16) {
                        throw IllegalArgumentException("Not 16-bit")
                    }
                    if (size % 2 == 1L) input.skip(1)
                } else if (name == "data") {
                    left = size
                    break
                } else {
                    input.skip(size + size % 2)
                }
            }
            if (channels == 0) throw IllegalArgumentException("No format in the .wav")
            this.channels = channels
            this.sampleRate = sampleRate
        }

        private fun readFully(into: ByteArray) {
            var got = 0
            while (got < into.size) {
                val n = input.read(into, got, into.size - got)
                if (n < 0) throw IllegalArgumentException("The .wav ends early")
                got += n
            }
        }

        /** Up to [max] bytes of samples into [into]; 0 at the end. */
        fun read(into: ByteArray, max: Int): Int {
            if (left <= 0) return 0
            val n = input.read(into, 0, minOf(max.toLong(), left).toInt())
            if (n <= 0) {
                left = 0
                return 0
            }
            left -= n
            return n
        }
    }

    private fun toM4a(source: File, target: File) {
        val wav = WavReader(source)
        val frameBytes = 2 * wav.channels
        val format = MediaFormat.createAudioFormat(
            MediaFormat.MIMETYPE_AUDIO_AAC, wav.sampleRate, wav.channels,
        ).apply {
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            setInteger(MediaFormat.KEY_BIT_RATE, BIT_RATE)
        }
        val encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        val muxer = MediaMuxer(target.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var muxerStarted = false
        try {
            encoder.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()
            val info = MediaCodec.BufferInfo()
            var chunk = ByteArray(0)
            var framesIn = 0L
            var inputDone = false
            var track = -1
            while (true) {
                if (!inputDone) {
                    val index = encoder.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        val buffer = encoder.getInputBuffer(index)!!
                        val room = buffer.remaining() - buffer.remaining() % frameBytes
                        if (chunk.size < room) chunk = ByteArray(room)
                        var size = 0
                        while (size < room) {
                            val n = wav.read(chunk, room - size)
                            if (n <= 0) break
                            buffer.put(chunk, 0, n)
                            size += n
                        }
                        // Only a cut-off file ends mid-frame: drop that bit.
                        size -= size % frameBytes
                        val timeUs = framesIn * 1_000_000L / wav.sampleRate
                        framesIn += size / frameBytes
                        inputDone = size == 0
                        val flags = if (inputDone) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0
                        encoder.queueInputBuffer(index, 0, size, timeUs, flags)
                    }
                }
                val index = encoder.dequeueOutputBuffer(info, TIMEOUT_US)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    track = muxer.addTrack(encoder.outputFormat)
                    muxer.start()
                    muxerStarted = true
                } else if (index >= 0) {
                    val isConfig = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    if (info.size > 0 && !isConfig) {
                        muxer.writeSampleData(track, encoder.getOutputBuffer(index)!!, info)
                    }
                    encoder.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
        } finally {
            wav.input.close()
            encoder.release()
            if (muxerStarted) muxer.stop()
            muxer.release()
        }
    }
}
