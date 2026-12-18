#include "clipboard.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <cstdint>
#include <memory>
#include <string>
#include <vector>

using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;

std::vector<uint8_t> Bytes(UINT format) {
  std::vector<uint8_t> bytes;
  HANDLE handle = GetClipboardData(format);
  if (!handle) return bytes;
  const auto* data = static_cast<const uint8_t*>(GlobalLock(handle));
  if (data) {
    bytes.assign(data, data + GlobalSize(handle));
    GlobalUnlock(handle);
  }
  return bytes;
}

std::string Utf8(const std::wstring& text) {
  if (text.empty()) return {};
  const int size = WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
                                       static_cast<int>(text.size()), nullptr,
                                       0, nullptr, nullptr);
  std::string out(size, '\0');
  WideCharToMultiByte(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()),
                      out.data(), size, nullptr, nullptr);
  return out;
}

// Everything that might hold the picture: a PNG (Firefox, some apps), the
// bitmap (every browser), the page snippet with the picture's address
// ("HTML Format", UTF-8) and plain text (a copied image address).
EncodableMap Read() {
  EncodableMap found;
  if (!OpenClipboard(nullptr)) return found;
  const UINT png = RegisterClipboardFormatW(L"PNG");
  const UINT html = RegisterClipboardFormatW(L"HTML Format");
  if (IsClipboardFormatAvailable(png)) {
    found[EncodableValue("png")] = EncodableValue(Bytes(png));
  }
  if (IsClipboardFormatAvailable(CF_DIB)) {
    found[EncodableValue("dib")] = EncodableValue(Bytes(CF_DIB));
  }
  if (IsClipboardFormatAvailable(html)) {
    const auto bytes = Bytes(html);
    found[EncodableValue("html")] =
        EncodableValue(std::string(bytes.begin(), bytes.end()).c_str());
  }
  if (IsClipboardFormatAvailable(CF_UNICODETEXT)) {
    HANDLE handle = GetClipboardData(CF_UNICODETEXT);
    if (const auto* text = static_cast<const wchar_t*>(GlobalLock(handle))) {
      // Never read past the clipboard's memory, even without an ending 0.
      const size_t most = GlobalSize(handle) / sizeof(wchar_t);
      found[EncodableValue("text")] =
          EncodableValue(Utf8(std::wstring(text, wcsnlen(text, most))));
      GlobalUnlock(handle);
    }
  }
  CloseClipboard();
  return found;
}

}  // namespace

void RegisterClipboardChannel(flutter::BinaryMessenger* messenger) {
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "offbeat/clipboard",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "read") {
      result->NotImplemented();
      return;
    }
    result->Success(EncodableValue(Read()));
  });
}
