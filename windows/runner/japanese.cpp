#include "japanese.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <mecab.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Globalization.h>

#include <algorithm>
#include <climits>
#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <utility>
#include <vector>

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using winrt::Windows::Globalization::JapanesePhoneticAnalyzer;

namespace {

// UTF-8 constants (C++20 u8"" is char8_t*, while MeCab uses char*).
constexpr const char* kParticle = "\xE5\x8A\xA9\xE8\xA9\x9E";      // 助詞
constexpr const char* kNoun = "\xE5\x90\x8D\xE8\xA9\x9E";          // 名詞
constexpr const char* kProperNoun =
    "\xE5\x9B\xBA\xE6\x9C\x89\xE5\x90\x8D\xE8\xA9\x9E";            // 固有名詞
constexpr const char* kPersonName = "\xE4\xBA\xBA\xE5\x90\x8D";    // 人名
constexpr const char* kSuffix = "\xE6\x8E\xA5\xE5\xB0\xBE";        // 接尾
constexpr const char* kRepeatMark = "\xE3\x80\x85";                // 々

constexpr const char* kHiraHa = "\xE3\x81\xAF";  // は
constexpr const char* kKataHa = "\xE3\x83\x8F";  // ハ
constexpr const char* kKataWa = "\xE3\x83\xAF";  // ワ
constexpr const char* kHiraHe = "\xE3\x81\xB8";  // へ
constexpr const char* kKataHe = "\xE3\x83\x98";  // ヘ
constexpr const char* kKataE = "\xE3\x82\xA8";   // エ
constexpr const char* kHiraWo = "\xE3\x82\x92";  // を
constexpr const char* kKataWo = "\xE3\x83\xB2";  // ヲ
constexpr const char* kKataO = "\xE3\x82\xAA";   // オ

std::mutex mecab_mutex;

// MeCab with the IPADIC dictionary (data\mecab-ipadic, see
// windows/mecab/CMakeLists.txt): the dictionary Kuromoji uses on the
// phone, so lyrics read the same on both. Loaded when first needed; null
// when it can't be, and then Windows' own analyzer reads instead.
mecab_t* Mecab() {
  static mecab_t* const mecab = []() -> mecab_t* {
    wchar_t exe[MAX_PATH];
    const DWORD length = ::GetModuleFileNameW(nullptr, exe, MAX_PATH);
    if (length == 0 || length == MAX_PATH) return nullptr;
    std::wstring folder(exe, length);
    folder.resize(folder.find_last_of(L'\\'));
    const std::string dictionary =
        winrt::to_string(folder + L"\\data\\mecab-ipadic");
    const std::string settings = dictionary + "\\mecabrc";
    const char* args[] = {"mecab", "-r", settings.c_str(), "-d",
                          dictionary.c_str()};
    return mecab_new(5, const_cast<char**>(args));
  }();
  return mecab;
}

mecab_lattice_t* Lattice() {
  static mecab_lattice_t* const lattice = mecab_lattice_new();
  return lattice;
}

bool NextUtf8(const std::string& s, size_t& i, uint32_t& cp) {
  if (i >= s.size()) return false;
  const uint8_t b0 = static_cast<uint8_t>(s[i]);
  if (b0 < 0x80) {
    cp = b0;
    i += 1;
    return true;
  }
  if ((b0 & 0xE0) == 0xC0 && i + 1 < s.size()) {
    cp = ((b0 & 0x1Fu) << 6) | (static_cast<uint8_t>(s[i + 1]) & 0x3Fu);
    i += 2;
    return true;
  }
  if ((b0 & 0xF0) == 0xE0 && i + 2 < s.size()) {
    cp = ((b0 & 0x0Fu) << 12) |
         ((static_cast<uint8_t>(s[i + 1]) & 0x3Fu) << 6) |
         (static_cast<uint8_t>(s[i + 2]) & 0x3Fu);
    i += 3;
    return true;
  }
  if ((b0 & 0xF8) == 0xF0 && i + 3 < s.size()) {
    cp = ((b0 & 0x07u) << 18) |
         ((static_cast<uint8_t>(s[i + 1]) & 0x3Fu) << 12) |
         ((static_cast<uint8_t>(s[i + 2]) & 0x3Fu) << 6) |
         (static_cast<uint8_t>(s[i + 3]) & 0x3Fu);
    i += 4;
    return true;
  }
  cp = b0;
  i += 1;
  return true;
}

void AppendUtf8_3(std::string& out, uint32_t cp) {
  out.push_back(static_cast<char>(0xE0u | ((cp >> 12) & 0x0Fu)));
  out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
  out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
}

bool IsKanjiCp(uint32_t cp) {
  return (cp >= 0x3400 && cp <= 0x4DBF) || (cp >= 0x4E00 && cp <= 0x9FFF) ||
         (cp >= 0xF900 && cp <= 0xFAFF);
}

// Katakana characters ァ..ヶ (U+30A1..U+30F6) have 1:1 3-byte UTF-8 Hiragana
// counterparts ぁ..ゖ (U+3041..U+3096, cp - 0x60).
bool IsConvertibleKatakana(uint32_t cp) {
  return cp >= 0x30A1 && cp <= 0x30F6;
}

bool IsKatakanaRunCp(uint32_t cp) {
  return (cp >= 0x30A1 && cp <= 0x30FA) || cp == 0x30FC;
}

int CountKanji(const std::string& s) {
  int count = 0;
  for (size_t i = 0; i < s.size();) {
    uint32_t cp = 0;
    NextUtf8(s, i, cp);
    if (IsKanjiCp(cp)) ++count;
  }
  return count;
}

bool HasKanjiAndKatakana(const std::string& s) {
  bool kanji = false, kata = false;
  for (size_t i = 0; i < s.size();) {
    uint32_t cp = 0;
    NextUtf8(s, i, cp);
    if (IsKanjiCp(cp)) kanji = true;
    if (IsConvertibleKatakana(cp)) kata = true;
    if (kanji && kata) return true;
  }
  return false;
}

std::vector<std::string> SplitFeature(const char* feature_cstr) {
  std::vector<std::string> fields;
  if (!feature_cstr) return fields;
  const std::string feature(feature_cstr);
  for (size_t at = 0;;) {
    const size_t comma = feature.find(',', at);
    fields.push_back(feature.substr(at, comma - at));
    if (comma == std::string::npos) break;
    at = comma + 1;
  }
  return fields;
}

struct Token {
  std::string written;
  std::string reading;
  size_t byte_start = 0;
  size_t byte_len = 0;
  bool known = false;
  bool common_noun = false;
};

struct ParseResult {
  bool ok = false;
  int unread_kanji = INT_MAX;
  long eos_cost = LONG_MAX;
  std::vector<Token> tokens;
};

// When MeCab's newspaper-trained Viterbi path picks a personal given name or
// surname (固有名詞,人名, e.g. 正義 -> マサヨシ "Masayoshi") that is NOT
// followed by a name suffix (さん, くん, ちゃん, 様, 氏, ...), prefer a common
// dictionary word with the exact same surface span (正義 -> 名詞,一般 -> セイギ).
std::string DisambiguatePersonName(
    mecab_lattice_t* lattice, const char* sentence, const mecab_node_t* node,
    const std::vector<std::string>& fields,
    const std::vector<std::string>& next_fields) {
  if (fields.size() <= 7) return "";
  if (fields[0] != kNoun || fields[1] != kProperNoun ||
      fields[2] != kPersonName) {
    return fields[7];
  }
  if (next_fields.size() >= 3 && next_fields[0] == kNoun &&
      next_fields[1] == kSuffix && next_fields[2] == kPersonName) {
    return fields[7];
  }
  const size_t surface_offset = static_cast<size_t>(node->surface - sentence);
  const size_t lead_space =
      node->rlength >= node->length ? (node->rlength - node->length) : 0;
  if (surface_offset < lead_space) return fields[7];
  const size_t begin_pos = surface_offset - lead_space;

  short best_wcost = SHRT_MAX;
  std::string best_reading;
  for (const mecab_node_t* alt =
           mecab_lattice_get_begin_nodes(lattice, begin_pos);
       alt != nullptr; alt = alt->bnext) {
    if (alt->stat != MECAB_NOR_NODE || alt->length != node->length ||
        alt->rlength != node->rlength) {
      continue;
    }
    const auto alt_fields = SplitFeature(alt->feature);
    if (alt_fields.size() <= 7 || alt_fields[7].empty() ||
        alt_fields[7] == "*") {
      continue;
    }
    if (alt_fields[1] == kProperNoun) continue;
    if (alt->wcost < best_wcost) {
      best_wcost = alt->wcost;
      best_reading = alt_fields[7];
    }
  }
  return best_reading.empty() ? fields[7] : best_reading;
}

ParseResult ParseLineWithLattice(mecab_t* mecab, mecab_lattice_t* lattice,
                                 const std::string& original_line,
                                 const std::string& query_line) {
  ParseResult res;
  if (query_line.size() != original_line.size()) return res;
  mecab_lattice_set_sentence2(lattice, query_line.c_str(), query_line.size());
  if (!mecab_parse_lattice(mecab, lattice)) return res;

  const char* sentence = mecab_lattice_get_sentence(lattice);
  std::vector<const mecab_node_t*> nodes;
  std::vector<std::vector<std::string>> all_fields;
  for (const mecab_node_t* node = mecab_lattice_get_bos_node(lattice);
       node != nullptr; node = node->next) {
    if (node->stat == MECAB_BOS_NODE || node->stat == MECAB_EOS_NODE) {
      continue;
    }
    nodes.push_back(node);
    all_fields.push_back(SplitFeature(node->feature));
  }

  static const std::vector<std::string> kEmptyFields;
  int unread = 0;
  res.tokens.reserve(nodes.size());
  for (size_t idx = 0; idx < nodes.size(); ++idx) {
    const mecab_node_t* node = nodes[idx];
    const auto& fields = all_fields[idx];
    const auto& next_fields =
        (idx + 1 < all_fields.size()) ? all_fields[idx + 1] : kEmptyFields;
    const size_t offset = static_cast<size_t>(node->surface - sentence);
    if (offset + node->length > original_line.size()) return ParseResult{};

    const std::string written = original_line.substr(offset, node->length);
    std::string reading =
        DisambiguatePersonName(lattice, sentence, node, fields, next_fields);

    if (!fields.empty() && fields[0] == kParticle) {
      if (written == kHiraHa || written == kKataHa) {
        reading = kKataWa;
      } else if (written == kHiraHe || written == kKataHe) {
        reading = kKataE;
      } else if (written == kHiraWo || written == kKataWo) {
        reading = kKataO;
      }
    }

    const bool has_dict_reading =
        node->stat == MECAB_NOR_NODE && !reading.empty() && reading != "*";
    if (reading.empty() || reading == "*") reading = written;
    if (written != kRepeatMark) unread += CountKanji(reading);

    const bool is_common_loan =
        has_dict_reading && fields.size() >= 2 && fields[0] == kNoun &&
        fields[1] != kProperNoun && node->length >= 9;
    res.tokens.push_back(
        {written, reading, offset, node->length, has_dict_reading,
         is_common_loan});
  }

  res.ok = true;
  res.unread_kanji = unread;
  res.eos_cost = mecab_lattice_get_eos_node(lattice)->cost;
  return res;
}

// Converts non-loanword Katakana runs (runs without 'ー' U+30FC, optionally
// skipping multi-kana dictionary nouns from [keep_spans]) into Hiragana while
// keeping exact UTF-8 byte offsets. Fixes poetic/archaic lyrics with Katakana
// okurigana & particles such as "千本桜 夜ニ紛レ" -> "夜に紛れ" (magire).
std::string KatakanaRunsToHiragana(
    const std::string& s,
    const std::vector<std::pair<size_t, size_t>>& keep_spans) {
  std::string out = s;
  for (size_t i = 0; i < s.size();) {
    const size_t char_start = i;
    uint32_t cp = 0;
    NextUtf8(s, i, cp);
    if (!IsKatakanaRunCp(cp)) continue;

    const size_t run_start = char_start;
    bool has_choonpu = (cp == 0x30FC);
    size_t run_end = i;
    while (run_end < s.size()) {
      size_t next_i = run_end;
      uint32_t next_cp = 0;
      NextUtf8(s, next_i, next_cp);
      if (!IsKatakanaRunCp(next_cp)) break;
      if (next_cp == 0x30FC) has_choonpu = true;
      run_end = next_i;
    }
    i = run_end;
    if (has_choonpu) continue;

    bool kept = false;
    for (const auto& [ks, kl] : keep_spans) {
      if (ks <= run_start && run_end <= ks + kl) {
        kept = true;
        break;
      }
    }
    if (kept) continue;

    std::string repl;
    repl.reserve(run_end - run_start);
    for (size_t p = run_start; p < run_end;) {
      uint32_t kcp = 0;
      NextUtf8(s, p, kcp);
      if (IsConvertibleKatakana(kcp)) {
        AppendUtf8_3(repl, kcp - 0x60);
      } else {
        AppendUtf8_3(repl, kcp);
      }
    }
    if (repl.size() == run_end - run_start) {
      out.replace(run_start, run_end - run_start, repl);
    }
  }
  return out;
}

bool IsSmallKanaCp(uint32_t cp) {
  return cp == 0x30A1 || cp == 0x30A3 || cp == 0x30A5 || cp == 0x30A7 ||
         cp == 0x30A9 || cp == 0x30C3 || cp == 0x30E3 || cp == 0x30E5 ||
         cp == 0x30E7 || cp == 0x30EE;
}

// Splits a 2-kanji compound's katakana reading into two halves on a mora
// boundary (keeping small ゃ/ゅ/ょ/っ/ァ..ォ attached to the preceding kana),
// e.g. "ライラク" -> ("ライ", "ラク").
std::pair<std::string, std::string> SplitTwoKanjiReading(
    const std::string& reading) {
  std::vector<std::string> morae;
  for (size_t i = 0; i < reading.size();) {
    const size_t start = i;
    uint32_t cp = 0;
    NextUtf8(reading, i, cp);
    const std::string ch = reading.substr(start, i - start);
    if (!morae.empty() && (IsSmallKanaCp(cp) || cp == 0x30FC)) {
      morae.back() += ch;
    } else {
      morae.push_back(ch);
    }
  }
  if (morae.size() < 2) return {"", ""};
  const size_t half = morae.size() / 2;
  std::string first, second;
  for (size_t i = 0; i < half; ++i) first += morae[i];
  for (size_t i = half; i < morae.size(); ++i) second += morae[i];
  return {first, second};
}

// Resolves AABB reduplicated 2-kanji compounds written "X々Y々" (such as
// "磊々落々" from "磊落" -> ライラク -> ライライ ラクラク) when individual
// single kanji X or Y lack standalone entries in IPADIC.
void ResolveReduplicatedCompounds(mecab_t* mecab, mecab_lattice_t* lattice,
                                  std::vector<Token>& tokens) {
  for (size_t i = 0; i + 3 < tokens.size(); ++i) {
    if (tokens[i + 1].written != kRepeatMark ||
        tokens[i + 3].written != kRepeatMark) {
      continue;
    }
    if (CountKanji(tokens[i].written) != 1 ||
        CountKanji(tokens[i + 2].written) != 1) {
      continue;
    }
    if (CountKanji(tokens[i].reading) == 0 &&
        CountKanji(tokens[i + 2].reading) == 0) {
      continue;
    }
    const std::string compound = tokens[i].written + tokens[i + 2].written;
    mecab_lattice_set_sentence2(lattice, compound.c_str(), compound.size());
    if (!mecab_parse_lattice(mecab, lattice)) continue;
    const mecab_node_t* first = mecab_lattice_get_bos_node(lattice)->next;
    if (!first || first->stat != MECAB_NOR_NODE ||
        first->length != compound.size()) {
      continue;
    }
    const auto fields = SplitFeature(first->feature);
    if (fields.size() <= 7 || fields[7].empty() || fields[7] == "*") continue;
    const auto [r1, r2] = SplitTwoKanjiReading(fields[7]);
    if (!r1.empty() && !r2.empty()) {
      if (CountKanji(tokens[i].reading) > 0) tokens[i].reading = r1;
      if (CountKanji(tokens[i + 2].reading) > 0) tokens[i + 2].reading = r2;
    }
  }
}

// The words of [line] as MeCab reads them, each followed by its reading in
// katakana, as Japanese.kt sends them. None without MeCab.
std::optional<EncodableList> MecabWords(const std::string& line) {
  std::lock_guard<std::mutex> lock(mecab_mutex);
  mecab_t* mecab = Mecab();
  mecab_lattice_t* lattice = Lattice();
  if (mecab == nullptr || lattice == nullptr) return std::nullopt;

  ParseResult best = ParseLineWithLattice(mecab, lattice, line, line);
  if (!best.ok) return std::nullopt;

  if (HasKanjiAndKatakana(line)) {
    auto better = [](const ParseResult& a, const ParseResult& b) {
      if (!a.ok) return false;
      if (a.unread_kanji != b.unread_kanji) {
        return a.unread_kanji < b.unread_kanji;
      }
      return a.eos_cost < b.eos_cost;
    };

    const std::string all_hira = KatakanaRunsToHiragana(line, {});
    if (all_hira != line) {
      ParseResult cand_a =
          ParseLineWithLattice(mecab, lattice, line, all_hira);
      if (better(cand_a, best)) best = std::move(cand_a);
    }

    std::vector<std::pair<size_t, size_t>> loan_spans;
    for (const auto& tok : best.tokens) {
      if (tok.common_noun) {
        loan_spans.emplace_back(tok.byte_start, tok.byte_len);
      }
    }
    if (!loan_spans.empty()) {
      const std::string selective_hira =
          KatakanaRunsToHiragana(line, loan_spans);
      if (selective_hira != line && selective_hira != all_hira) {
        ParseResult cand_b =
            ParseLineWithLattice(mecab, lattice, line, selective_hira);
        if (better(cand_b, best)) best = std::move(cand_b);
      }
    }
  }

  ResolveReduplicatedCompounds(mecab, lattice, best.tokens);

  // If any single rare kanji is still unread and Windows' Japanese analyzer
  // is installed, ask it for that token alone.
  for (auto& tok : best.tokens) {
    if (tok.written != kRepeatMark && CountKanji(tok.reading) > 0) {
      try {
        std::wstring yomi;
        for (const auto& w : JapanesePhoneticAnalyzer::GetWords(
                 winrt::to_hstring(tok.written))) {
          yomi += w.YomiText();
        }
        const std::string fallback = winrt::to_string(yomi);
        if (!fallback.empty() && CountKanji(fallback) == 0) {
          tok.reading = fallback;
        }
      } catch (...) {
      }
    }
  }

  EncodableList out;
  out.reserve(best.tokens.size() * 2);
  for (const auto& tok : best.tokens) {
    out.emplace_back(tok.written);
    out.emplace_back(tok.reading);
  }
  return out;
}

// The analyzer takes at most 100 characters at a time.
constexpr size_t kMaxInput = 100;

// The words of [line] as Windows' analyzer reads them (it needs Windows'
// Japanese language), each followed by its reading in hiragana: written
// form, reading, written form, ...
EncodableList Words(const std::string& line) {
  EncodableList out;
  const std::wstring text(winrt::to_hstring(line));
  for (size_t at = 0; at < text.size(); at += kMaxInput) {
    const auto part = text.substr(at, kMaxInput);
    for (const auto& word : JapanesePhoneticAnalyzer::GetWords(part)) {
      const std::wstring written(word.DisplayText());
      std::wstring reading(word.YomiText());
      // Particles are said differently from how they're written; a lone
      // は, へ or を that doesn't start a phrase is one.
      if (!word.IsPhraseStart()) {
        if (written == L"は") reading = L"わ";       // は → わ
        else if (written == L"へ") reading = L"え";  // へ → え
        else if (written == L"を") reading = L"お";  // を → お
      }
      // Unknown words (names, English) keep how they're written.
      if (reading.empty()) reading = written;
      out.emplace_back(winrt::to_string(written));
      out.emplace_back(winrt::to_string(reading));
    }
  }
  return out;
}

std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;

}  // namespace

void RegisterJapaneseChannel(flutter::BinaryMessenger* messenger) {
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "offbeat/japanese",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "words") {
      result->NotImplemented();
      return;
    }
    try {
      EncodableList lines;
      if (const auto* args = std::get_if<EncodableMap>(call.arguments())) {
        const auto found = args->find(EncodableValue("lines"));
        if (found != args->end()) {
          for (const auto& line : std::get<EncodableList>(found->second)) {
            const auto& text = std::get<std::string>(line);
            auto words = MecabWords(text);
            lines.emplace_back(words ? std::move(*words) : Words(text));
          }
        }
      }
      result->Success(EncodableValue(lines));
    } catch (const winrt::hresult_error& e) {
      result->Error("failed", winrt::to_string(e.message()));
    } catch (const std::exception& e) {
      result->Error("failed", e.what());
    }
  });
}
