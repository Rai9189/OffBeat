package com.rai9189.offbeat

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.nio.ByteBuffer

/**
 * Copies the audio of a song into a plain .m4a, sample for sample, so its
 * tags can be written (lib/providers/song_editor_provider.dart). For M4A
 * that downloaders save as ".mp3" in YouTube's streaming (DASH) layout,
 * which tag writers can't change. Nothing is decoded: the sound is the same.
 */
object Remux {
    private val main = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "toM4a" -> {
                val from = File(call.argument<String>("from")!!)
                val to = File(call.argument<String>("to")!!)
                Thread {
                    try {
                        toM4a(from, to)
                        main.post { result.success(null) }
                    } catch (e: Exception) {
                        to.delete()
                        main.post { result.error("failed", e.message, null) }
                    }
                }.start()
            }
            else -> result.notImplemented()
        }
    }

    private fun toM4a(from: File, to: File) {
        val extractor = MediaExtractor()
        try {
            extractor.setDataSource(from.path)
            val track = (0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            }
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val muxer = MediaMuxer(to.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            try {
                val out = muxer.addTrack(format)
                muxer.start()
                val size = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) {
                    format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE)
                } else {
                    0
                }
                val buffer = ByteBuffer.allocate(maxOf(size, 256 * 1024))
                val info = MediaCodec.BufferInfo()
                var samples = 0
                while (true) {
                    val read = extractor.readSampleData(buffer, 0)
                    if (read < 0) break
                    info.set(
                        0,
                        read,
                        extractor.sampleTime,
                        if (extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) {
                            MediaCodec.BUFFER_FLAG_KEY_FRAME
                        } else {
                            0
                        },
                    )
                    muxer.writeSampleData(out, buffer, info)
                    samples++
                    extractor.advance()
                }
                check(samples > 0) { "No audio found" }
                muxer.stop()
            } finally {
                muxer.release()
            }
        } finally {
            extractor.release()
        }
    }
}
