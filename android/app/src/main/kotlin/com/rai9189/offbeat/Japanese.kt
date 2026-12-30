package com.rai9189.offbeat

import android.os.Handler
import android.os.Looper
import com.atilika.kuromoji.ipadic.Token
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

    private fun isKanji(c: Char): Boolean =
        c in '\u3400'..'\u4DBF' || c in '\u4E00'..'\u9FFF' || c in '\uF900'..'\uFAFF'

    private fun isConvertibleKatakana(c: Char): Boolean = c in '\u30A1'..'\u30F6'

    private fun isKatakanaRun(c: Char): Boolean = c in '\u30A1'..'\u30FA' || c == '\u30FC'

    private fun countKanji(s: String): Int = s.count(::isKanji)

    private data class Candidate(
        val pairs: MutableList<Pair<String, String>>,
        val unreadKanji: Int,
        val unknownTokens: Int,
    )

    // Disambiguates common nouns misread as given names (e.g. 正義 -> セイギ
    // instead of マサヨシ) when not followed by a name honorific suffix.
    private fun commonReadingForName(token: Token, next: Token?): String? {
        val raw = token.reading
        if (token.partOfSpeechLevel1 != "名詞" ||
            token.partOfSpeechLevel2 != "固有名詞" ||
            token.partOfSpeechLevel3 != "人名"
        ) {
            return raw
        }
        if (next != null &&
            next.partOfSpeechLevel1 == "名詞" &&
            next.partOfSpeechLevel2 == "接尾" &&
            next.partOfSpeechLevel3 == "人名"
        ) {
            return raw
        }
        val probe = tokenizer.tokenize("その${token.surface}を")
        val middle = probe.firstOrNull {
            it.position == 2 && it.surface == token.surface &&
                it.partOfSpeechLevel2 != "固有名詞" &&
                !it.reading.isNullOrEmpty() && it.reading != "*"
        }
        return middle?.reading ?: raw
    }

    private fun parseCandidate(original: String, query: String): Candidate {
        val tokens = tokenizer.tokenize(query)
        val out = ArrayList<Pair<String, String>>(tokens.size)
        var unread = 0
        var unknowns = 0
        for (i in tokens.indices) {
            val token = tokens[i]
            val next = tokens.getOrNull(i + 1)
            val start = token.position
            val end = (start + token.surface.length).coerceAtMost(original.length)
            val written = if (start in 0..end) original.substring(start, end) else token.surface
            val dictReading = commonReadingForName(token, next)
            val hasReading = token.isKnown && !dictReading.isNullOrEmpty() && dictReading != "*"
            if (!hasReading && written.isNotBlank()) unknowns++
            val reading = when {
                token.partOfSpeechLevel1 == "助詞" && (written == "は" || written == "ハ") -> "ワ"
                token.partOfSpeechLevel1 == "助詞" && (written == "へ" || written == "ヘ") -> "エ"
                token.partOfSpeechLevel1 == "助詞" && (written == "を" || written == "ヲ") -> "オ"
                dictReading.isNullOrEmpty() || dictReading == "*" -> written
                else -> dictReading
            }
            if (written != "々") unread += countKanji(reading)
            out.add(written to reading)
        }
        return Candidate(out, unread, unknowns)
    }

    private fun katakanaRunsToHiragana(s: String): String {
        val sb = StringBuilder(s)
        var i = 0
        while (i < s.length) {
            if (!isKatakanaRun(s[i])) {
                i++
                continue
            }
            val start = i
            var hasChoonpu = false
            while (i < s.length && isKatakanaRun(s[i])) {
                if (s[i] == '\u30FC') hasChoonpu = true
                i++
            }
            if (!hasChoonpu) {
                for (p in start until i) {
                    if (isConvertibleKatakana(sb[p])) {
                        sb.setCharAt(p, (sb[p].code - 0x60).toChar())
                    }
                }
            }
        }
        return sb.toString()
    }

    private fun splitTwoKanjiReading(reading: String): Pair<String, String>? {
        val small = setOf('ァ', 'ィ', 'ゥ', 'ェ', 'ォ', 'ッ', 'ャ', 'ュ', 'ョ', 'ヮ', 'ー')
        val morae = mutableListOf<String>()
        for (ch in reading) {
            if (morae.isNotEmpty() && ch in small) {
                morae[morae.lastIndex] = morae.last() + ch
            } else {
                morae.add(ch.toString())
            }
        }
        if (morae.size < 2) return null
        val half = morae.size / 2
        return morae.subList(0, half).joinToString("") to
            morae.subList(half, morae.size).joinToString("")
    }

    /** The words of [line], each with its reading in katakana. */
    private fun words(line: String): List<Pair<String, String>> {
        var best = parseCandidate(line, line)
        if (line.any(::isKanji) && line.any(::isConvertibleKatakana)) {
            val hira = katakanaRunsToHiragana(line)
            if (hira != line) {
                val cand = parseCandidate(line, hira)
                if (cand.unreadKanji < best.unreadKanji ||
                    (cand.unreadKanji == best.unreadKanji &&
                        cand.unknownTokens < best.unknownTokens)
                ) {
                    best = cand
                }
            }
        }
        // Resolve "X々Y々" reduplicated compounds (e.g. "磊々落々" from "磊落").
        val pairs = best.pairs
        var i = 0
        while (i + 3 < pairs.size) {
            if (pairs[i + 1].first == "々" && pairs[i + 3].first == "々" &&
                countKanji(pairs[i].first) == 1 && countKanji(pairs[i + 2].first) == 1 &&
                (countKanji(pairs[i].second) > 0 || countKanji(pairs[i + 2].second) > 0)
            ) {
                val compound = pairs[i].first + pairs[i + 2].first
                val cTokens = tokenizer.tokenize(compound)
                if (cTokens.size == 1 && cTokens[0].isKnown &&
                    !cTokens[0].reading.isNullOrEmpty() && cTokens[0].reading != "*"
                ) {
                    val split = splitTwoKanjiReading(cTokens[0].reading)
                    if (split != null) {
                        if (countKanji(pairs[i].second) > 0) {
                            pairs[i] = pairs[i].first to split.first
                        }
                        if (countKanji(pairs[i + 2].second) > 0) {
                            pairs[i + 2] = pairs[i + 2].first to split.second
                        }
                    }
                }
            }
            i++
        }
        return pairs
    }
}
