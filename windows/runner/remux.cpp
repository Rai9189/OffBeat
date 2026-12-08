#include "remux.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <winrt/base.h>

#include <memory>
#include <stdexcept>
#include <string>

using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;

void Check(HRESULT hr, const char* step) {
  if (FAILED(hr)) {
    throw std::runtime_error(std::string(step) + " failed (0x" +
                             [hr] {
                               char text[16];
                               sprintf_s(text, "%08lX",
                                         static_cast<unsigned long>(hr));
                               return std::string(text);
                             }() +
                             ")");
  }
}

std::wstring Wide(const std::string& text) {
  return std::wstring(winrt::to_hstring(text));
}

// Copies the first audio stream of [from] into a new .m4a at [to].
void ToM4a(const std::wstring& from, const std::wstring& to) {
  // The file says ".mp3", so tell Media Foundation what it really holds.
  winrt::com_ptr<IMFByteStream> input;
  Check(MFCreateFile(MF_ACCESSMODE_READ, MF_OPENMODE_FAIL_IF_NOT_EXIST,
                     MF_FILEFLAGS_NONE, from.c_str(), input.put()),
        "Opening the song");
  if (auto attributes = input.try_as<IMFAttributes>()) {
    attributes->SetString(MF_BYTESTREAM_CONTENT_TYPE, L"audio/mp4");
  }
  winrt::com_ptr<IMFSourceReader> reader;
  Check(MFCreateSourceReaderFromByteStream(input.get(), nullptr, reader.put()),
        "Reading the song");
  const DWORD stream = static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
  winrt::com_ptr<IMFMediaType> type;
  Check(reader->GetNativeMediaType(stream, 0, type.put()),
        "Finding the audio");
  Check(reader->SetCurrentMediaType(stream, nullptr, type.get()),
        "Choosing the audio");

  winrt::com_ptr<IMFSinkWriter> writer;
  Check(MFCreateSinkWriterFromURL(to.c_str(), nullptr, nullptr, writer.put()),
        "Creating the .m4a");
  DWORD out = 0;
  Check(writer->AddStream(type.get(), &out), "Adding the audio");
  // Same type in as out: samples are copied, not encoded again.
  Check(writer->SetInputMediaType(out, type.get(), nullptr),
        "Copying the audio as it is");
  Check(writer->BeginWriting(), "Starting to write");

  int samples = 0;
  while (true) {
    DWORD flags = 0;
    LONGLONG time = 0;
    winrt::com_ptr<IMFSample> sample;
    Check(reader->ReadSample(stream, 0, nullptr, &flags, &time, sample.put()),
          "Reading audio");
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
    if (!sample) continue;
    Check(writer->WriteSample(out, sample.get()), "Writing audio");
    ++samples;
  }
  if (samples == 0) throw std::runtime_error("No audio found");
  Check(writer->Finalize(), "Finishing the .m4a");
}

}  // namespace

void RegisterRemuxChannel(flutter::BinaryMessenger* messenger) {
  MFStartup(MF_VERSION, MFSTARTUP_LITE);
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "offbeat/remux",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "toM4a") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    if (!args || !args->count(EncodableValue("from")) ||
        !args->count(EncodableValue("to"))) {
      result->Error("failed", "from and to are needed");
      return;
    }
    const auto from = args->find(EncodableValue("from"));
    const auto to = args->find(EncodableValue("to"));
    const auto target = Wide(std::get<std::string>(to->second));
    // ponytail: runs on the window's thread; a few MB copy in well under a
    // second. Move to a worker thread if long files make the window stall.
    try {
      ToM4a(Wide(std::get<std::string>(from->second)), target);
      result->Success();
    } catch (const std::exception& e) {
      DeleteFileW(target.c_str());
      result->Error("failed", e.what());
    }
  });
}
