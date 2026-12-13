package com.rai9189.offbeat

import android.media.audiofx.Equalizer
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The equalizer on the player's audio session, for
 * lib/services/sound_effects.dart. An object, so it lives on while the
 * activity is gone and music plays in the background.
 *
 * Bass boost is done with the equalizer's low bands: on Samsung phones the
 * BassBoost effect (and reverb) can hardly be heard.
 */
object SoundEffects {
    private var session = 0
    private var equalizer: Equalizer? = null

    // What the app asked for, put back when the equalizer gets control back.
    private var wantEnabled = false
    private val wantLevels = mutableMapOf<Short, Short>()

    // Copies on other sessions: the player fading out the ending song in a
    // crossfade, so its sound doesn't change when the song moves over.
    private val mirrors = mutableMapOf<Int, Equalizer>()

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "attach" -> result.success(attach(call.argument<Int>("session")!!))
                "setEqualizer" -> {
                    wantEnabled = call.argument<Boolean>("enabled")!!
                    equalizer?.let(::setEnabled)
                    mirrors.values.forEach(::setEnabled)
                    result.success(null)
                }
                "setBandLevel" -> {
                    val band = call.argument<Int>("band")!!.toShort()
                    val level = call.argument<Int>("level")!!.toShort()
                    wantLevels[band] = level
                    equalizer?.setBandLevel(band, level)
                    mirrors.values.forEach { it.setBandLevel(band, level) }
                    result.success(null)
                }
                "mirror" -> {
                    mirror(call.argument<Int>("session")!!)
                    result.success(null)
                }
                "releaseMirror" -> {
                    mirrors.remove(call.argument<Int>("session")!!)?.release()
                    result.success(null)
                }
                "presetLevels" -> result.success(
                    presetLevels(equalizer!!, call.argument<Int>("preset")!!),
                )
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("effect", e.toString(), null)
        }
    }

    /**
     * Puts the equalizer on [newSession] and describes it, or returns null
     * when this phone has none.
     */
    private fun attach(newSession: Int): Map<String, Any>? {
        if (newSession != session) {
            equalizer?.release()
            session = newSession
            wantLevels.clear()
            wantEnabled = false
            equalizer = try {
                // Samsung's SoundAlive also sets an equalizer on every
                // session when a song starts, resetting it to flat. A higher
                // priority keeps control with us; should SoundAlive take it
                // anyway, our settings go back on when control returns.
                Equalizer(PRIORITY, newSession).apply {
                    enabled = false
                    setControlStatusListener { _, granted ->
                        Log.i(TAG, "Equalizer control: $granted")
                        if (granted) reapply()
                    }
                }
            } catch (_: Exception) {
                // No equalizer, or it can't go on this session.
                null
            }
        }
        val eq = equalizer ?: return null
        val range = eq.bandLevelRange
        return mapOf(
            "minLevel" to range[0].toInt(),
            "maxLevel" to range[1].toInt(),
            "frequencies" to (0 until eq.numberOfBands).map {
                eq.getCenterFreq(it.toShort()) / 1000
            },
            "levels" to bandLevels(eq),
            "presets" to (0 until eq.numberOfPresets).map {
                eq.getPresetName(it.toShort())
            },
        )
    }

    /**
     * The band levels of [preset]. Using a preset sets the bands; the app
     * then sets them again with its bass boost on top.
     */
    private fun presetLevels(eq: Equalizer, preset: Int): List<Int> {
        eq.usePreset(preset.toShort())
        return bandLevels(eq)
    }

    private fun mirror(session: Int) {
        if (equalizer == null || session == this.session) return
        mirrors.remove(session)?.release()
        try {
            val eq = Equalizer(PRIORITY, session)
            for ((band, level) in wantLevels) eq.setBandLevel(band, level)
            setEnabled(eq)
            mirrors[session] = eq
        } catch (e: Exception) {
            Log.w(TAG, "Couldn't copy the equalizer: $e")
        }
    }

    private fun reapply() {
        val eq = equalizer ?: return
        try {
            for ((band, level) in wantLevels) eq.setBandLevel(band, level)
            setEnabled(eq)
        } catch (e: Exception) {
            Log.w(TAG, "Couldn't put the equalizer back: $e")
        }
    }

    /**
     * When a song starts, Android moves the equalizer to a new output and
     * leaves it off there, but AudioEffect still thinks it is on and skips
     * setEnabled(true). Switching it off first makes the call go through.
     */
    private fun setEnabled(eq: Equalizer) {
        eq.enabled = false
        if (wantEnabled) eq.enabled = true
    }

    private fun bandLevels(eq: Equalizer): List<Int> =
        (0 until eq.numberOfBands).map { eq.getBandLevel(it.toShort()).toInt() }

    private const val TAG = "SoundEffects"
    private const val PRIORITY = 1000
}
