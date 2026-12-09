#include "japanese.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <mecab.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Globalization.h>

#include <memory>
#include <optional>
#include <string>
#include <vector>

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using winrt::Windows::Globalization::JapanesePhoneticAnalyzer;

namespace {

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

// The words of [line] as MeCab reads them, each followed by its reading in
// katakana, as Japanese.kt sends them. None without MeCab.
std::optional<EncodableList> MecabWords(const std::string& line) {
  mecab_t* mecab = Mecab();
  if (mecab == nullptr) return std::nullopt;
  EncodableList out;
  for (const mecab_node_t* node = mecab_sparse_tonode(mecab, line.c_str());
       node != nullptr; node = node->next) {
    if (node->stat == MECAB_BOS_NODE || node->stat == MECAB_EOS_NODE) {
      continue;
    }
    const std::string written(node->surface, node->length);
    // Part of speech, three finer kinds, conjugation, form, base form,
    // reading, pronunciation; unknown words stop before the reading.
    std::vector<std::string> fields;
    const std::string feature(node->feature);
    for (size_t at = 0;;) {
      const size_t comma = feature.find(',', at);
      fields.push_back(feature.substr(at, comma - at));
      if (comma == std::string::npos) break;
      at = comma + 1;
    }
    std::string reading = fields.size() > 7 ? fields[7] : "";
    // Particles are said differently from how they're written.
    // (UTF-8 bytes: MeCab speaks UTF-8, and u8"" isn't std::string in C++20.)
    if (fields[0] == "\xE5\x8A\xA9\xE8\xA9\x9E") {                // 助詞
      if (written == "\xE3\x81\xAF") reading = "\xE3\x83\xAF";       // は → ワ
      else if (written == "\xE3\x81\xB8") reading = "\xE3\x82\xA8";  // へ → エ
      else if (written == "\xE3\x82\x92") reading = "\xE3\x82\xAA";  // を → オ
    }
    // Unknown words (names, English) keep how they're written.
    if (reading.empty() || reading == "*") reading = written;
    out.emplace_back(written);
    out.emplace_back(reading);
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
