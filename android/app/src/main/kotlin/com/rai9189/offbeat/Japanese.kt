package com.rai9189.offbeat

import android.os.Handler
import android.os.Looper
import com.atilika.kuromoji.ipadic.Tokenizer
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * How Japanese lyrics are read, for romanized lyrics (lib/services/romanizer.dart).
 * Kuromoji splits each line into words and gives each its reading in
 * katakana; Dart turns that into romaji, and shows the words when a
 * reading is fixed by hand.
 */
object Japanese {
    // The dictionary takes a moment to load, so only when first needed.
    private val tokenizer by lazy { Tokenizer() }
    private val main = Handler(Looper.getMainLooper())

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Each line as words: written form and katakana reading, one
            // after the other.
            "words" -> {
                val lines = call.argument<List<String>>("lines") ?: emptyList()
                Thread {
                    try {
                        val words = lines.map { line ->
                            words(line).flatMap { (surface, reading) -> listOf(surface, reading) }
                        }
                        main.post { result.success(words) }
                    } catch (e: Exception) {
                        main.post { result.error("failed", e.message, null) }
                    }
                }.start()
            }
            else -> result.notImplemented()
        }
    }

    /** The words of [line], each with its reading in katakana. */
    private fun words(line: String): List<Pair<String, String>> =
        tokenizer.tokenize(line).map { token ->
            val reading = token.reading
            token.surface to when {
                // Particles are said differently from how they're written.
                token.partOfSpeechLevel1 == "助詞" && token.surface == "は" -> "ワ"
                token.partOfSpeechLevel1 == "助詞" && token.surface == "へ" -> "エ"
                token.partOfSpeechLevel1 == "助詞" && token.surface == "を" -> "オ"
                // Unknown words (names, English) keep how they're written.
                reading == null || reading == "*" -> token.surface
                else -> reading
            }
        }
}
