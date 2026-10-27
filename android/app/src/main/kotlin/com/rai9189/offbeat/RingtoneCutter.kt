package com.rai9189.offbeat

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Cuts a part of a song and encodes it as AAC (.m4a). Android has no MP3
 * encoder, and re-encoding gives an exact, click-free cut with an optional
 * fade in and out.
 *
 * ponytail: the whole part is decoded into memory first (about 10 MB per
 * minute of stereo audio). Fine for ringtones; stream it if parts get long.
 */
object RingtoneCutter {
    private const val TIMEOUT_US = 10_000L
    private const val FADE_US = 1_000_000L
    private const val BIT_RATE = 192_000

    fun cut(source: String, target: File, startUs: Long, endUs: Long, fade: Boolean) {
        val pcm = decode(source, startUs, endUs)
        if (pcm.bytes.isEmpty()) throw IllegalArgumentException("No audio in this part")
        if (fade) fadeInOut(pcm)
        encode(pcm, target)
    }

    private class Pcm(val bytes: ByteArray, val sampleRate: Int, val channels: Int) {
        /** Bytes per frame: one 16-bit sample per channel. */
        val frameBytes get() = 2 * channels
    }

    private fun decode(source: String, startUs: Long, endUs: Long): Pcm {
        val extractor = MediaExtractor()
        var decoder: MediaCodec? = null
        try {
            extractor.setDataSource(source)
            val track = (0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!
                    .startsWith("audio/")
            }
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            var sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

            decoder = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            decoder.configure(format, null, null, 0)
            decoder.start()

            val out = ByteArrayOutputStream()
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            while (true) {
                if (!inputDone) {
                    val index = decoder.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        val buffer = decoder.getInputBuffer(index)!!
                        val size = extractor.readSampleData(buffer, 0)
                        val time = extractor.sampleTime
                        if (size < 0 || time > endUs) {
                            decoder.queueInputBuffer(
                                index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(index, 0, size, time, 0)
                            extractor.advance()
                        }
                    }
                }
                val index = decoder.dequeueOutputBuffer(info, TIMEOUT_US)
                if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    sampleRate = decoder.outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                    channels = decoder.outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                } else if (index >= 0) {
                    // Keep only the samples between start and end.
                    val frameBytes = 2 * channels
                    val frames = info.size / frameBytes
                    val first = framesBetween(info.presentationTimeUs, startUs, sampleRate)
                        .coerceIn(0, frames)
                    val last = framesBetween(info.presentationTimeUs, endUs, sampleRate)
                        .coerceIn(0, frames)
                    if (last > first) {
                        val chunk = ByteArray((last - first) * frameBytes)
                        val buffer = decoder.getOutputBuffer(index)!!
                        buffer.position(info.offset + first * frameBytes)
                        buffer.get(chunk)
                        out.write(chunk)
                    }
                    decoder.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            return Pcm(out.toByteArray(), sampleRate, channels)
        } finally {
            decoder?.release()
            extractor.release()
        }
    }

    /** Frames from [fromUs] to [toUs]; negative when [toUs] comes first. */
    private fun framesBetween(fromUs: Long, toUs: Long, sampleRate: Int): Int =
        ((toUs - fromUs) * sampleRate / 1_000_000L).toInt()

    /** Raises the volume over the first second and lowers it over the last. */
    private fun fadeInOut(pcm: Pcm) {
        val samples = ByteBuffer.wrap(pcm.bytes).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
        val frames = samples.limit() / pcm.channels
        val fadeFrames = minOf(pcm.sampleRate * FADE_US / 1_000_000L, frames / 2L)
            .toInt().coerceAtLeast(1)
        for (frame in 0 until frames) {
            val gain = minOf(frame, frames - 1 - frame, fadeFrames).toFloat() / fadeFrames
            if (gain >= 1f) continue
            for (channel in 0 until pcm.channels) {
                val i = frame * pcm.channels + channel
                samples.put(i, (samples.get(i) * gain).toInt().toShort())
            }
        }
    }

    private fun encode(pcm: Pcm, target: File) {
        val format = MediaFormat.createAudioFormat(
            MediaFormat.MIMETYPE_AUDIO_AAC, pcm.sampleRate, pcm.channels,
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
            var offset = 0
            var inputDone = false
            var track = -1
            while (true) {
                if (!inputDone) {
                    val index = encoder.dequeueInputBuffer(TIMEOUT_US)
                    if (index >= 0) {
                        val buffer = encoder.getInputBuffer(index)!!
                        var size = minOf(buffer.remaining(), pcm.bytes.size - offset)
                        size -= size % pcm.frameBytes
                        buffer.put(pcm.bytes, offset, size)
                        val timeUs = offset.toLong() / pcm.frameBytes * 1_000_000L / pcm.sampleRate
                        offset += size
                        inputDone = offset >= pcm.bytes.size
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
            encoder.release()
            if (muxerStarted) muxer.stop()
            muxer.release()
        }
    }
}
