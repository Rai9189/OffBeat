#include "japanese.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Globalization.h>

#include <memory>
#include <string>
#include <vector>

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;
using winrt::Windows::Globalization::JapanesePhoneticAnalyzer;

namespace {

// The analyzer takes at most 100 characters at a time.
constexpr size_t kMaxInput = 100;

// The words of [line], each followed by its reading in hiragana, as
// Japanese.kt sends them: written form, reading, written form, ...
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
            lines.emplace_back(Words(std::get<std::string>(line)));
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
