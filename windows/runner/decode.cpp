#include "decode.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <mfapi.h>
#include <mferror.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <winrt/base.h>

#include <cstdint>
#include <cstdio>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <string>
#include <thread>
#include <variant>

using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

using Result = std::unique_ptr<flutter::MethodResult<EncodableValue>>;

// What a worker thread hands back to the window's thread.
struct Done {
  Result result;
  int channels = 0;
  int sample_rate = 0;
  std::string error;  // Empty when it worked.
};

std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;
HWND target_window = nullptr;
std::mutex done_lock;
std::map<WPARAM, Done> finished;
WPARAM next_id = 1;

void Check(HRESULT hr, const char* step) {
  if (FAILED(hr)) {
    char text[16];
    sprintf_s(text, "%08lX", static_cast<unsigned long>(hr));
    throw std::runtime_error(std::string(step) + " failed (0x" + text + ")");
  }
}

std::wstring Wide(const std::string& text) {
  return std::wstring(winrt::to_hstring(text));
}

// A reader for [path]; [mp4] says the file holds MP4 audio whatever its
// name says (an M4A saved as ".mp3").
winrt::com_ptr<IMFSourceReader> OpenReader(const std::wstring& path,
                                           bool mp4) {
  winrt::com_ptr<IMFByteStream> input;
  Check(MFCreateFile(MF_ACCESSMODE_READ, MF_OPENMODE_FAIL_IF_NOT_EXIST,
                     MF_FILEFLAGS_NONE, path.c_str(), input.put()),
        "Opening the song");
  if (mp4) {
    if (auto attributes = input.try_as<IMFAttributes>()) {
      attributes->SetString(MF_BYTESTREAM_CONTENT_TYPE, L"audio/mp4");
    }
  }
  winrt::com_ptr<IMFSourceReader> reader;
  Check(MFCreateSourceReaderFromByteStream(input.get(), nullptr, reader.put()),
        "Reading the song");
  return reader;
}

void WriteHeader(FILE* file, int channels, int sample_rate, uint32_t bytes) {
  const uint16_t bits = 16;
  const uint16_t block = static_cast<uint16_t>(channels * bits / 8);
  const uint32_t rate = static_cast<uint32_t>(sample_rate);
  const uint32_t byte_rate = rate * block;
  const uint32_t riff = 36 + bytes;
  const uint32_t fmt_size = 16;
  const uint16_t pcm = 1;
  const uint16_t count = static_cast<uint16_t>(channels);
  fseek(file, 0, SEEK_SET);
  fwrite("RIFF", 1, 4, file);
  fwrite(&riff, 4, 1, file);
  fwrite("WAVEfmt ", 1, 8, file);
  fwrite(&fmt_size, 4, 1, file);
  fwrite(&pcm, 2, 1, file);
  fwrite(&count, 2, 1, file);
  fwrite(&rate, 4, 1, file);
  fwrite(&byte_rate, 4, 1, file);
  fwrite(&block, 2, 1, file);
  fwrite(&bits, 2, 1, file);
  fwrite("data", 1, 4, file);
  fwrite(&bytes, 4, 1, file);
}

// Decodes the first audio stream of [from], read as MP4 audio when [mp4],
// into a 16-bit .wav at [to].
void ToWav(const std::wstring& from, const std::wstring& to, bool mp4,
           Done& done) {
  const DWORD stream = static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
  winrt::com_ptr<IMFSourceReader> reader = OpenReader(from, mp4);
  winrt::com_ptr<IMFMediaType> pcm;
  Check(MFCreateMediaType(pcm.put()), "Making the PCM type");
  pcm->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  pcm->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
  pcm->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  // Always 44.1 kHz stereo, what the karaoke model was trained on: Media
  // Foundation resamples (some songs are 48 kHz) and doubles mono.
  pcm->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, 44100);
  pcm->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, 2);
  pcm->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, 4);
  pcm->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 44100 * 4);
  Check(reader->SetCurrentMediaType(stream, nullptr, pcm.get()),
        "Choosing PCM");
  winrt::com_ptr<IMFMediaType> actual;
  Check(reader->GetCurrentMediaType(stream, actual.put()), "Reading the type");
  UINT32 channels = 0, rate = 0;
  actual->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &channels);
  actual->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate);
  if (channels == 0 || rate == 0) throw std::runtime_error("Unknown format");

  FILE* file = nullptr;
  if (_wfopen_s(&file, to.c_str(), L"wb") != 0 || !file) {
    throw std::runtime_error("Creating the .wav failed");
  }
  uint64_t bytes = 0;
  try {
    WriteHeader(file, channels, rate, 0);
    while (true) {
      DWORD flags = 0;
      winrt::com_ptr<IMFSample> sample;
      Check(reader->ReadSample(stream, 0, nullptr, &flags, nullptr,
                               sample.put()),
            "Reading audio");
      if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
      if (!sample) continue;
      winrt::com_ptr<IMFMediaBuffer> buffer;
      Check(sample->ConvertToContiguousBuffer(buffer.put()), "Joining audio");
      BYTE* data = nullptr;
      DWORD length = 0;
      Check(buffer->Lock(&data, nullptr, &length), "Locking audio");
      fwrite(data, 1, length, file);
      buffer->Unlock();
      bytes += length;
    }
    if (bytes == 0) throw std::runtime_error("No audio found");
    if (bytes > 0xFFFFFFFF - 36) throw std::runtime_error("Song too long");
    WriteHeader(file, channels, rate, static_cast<uint32_t>(bytes));
    fclose(file);
  } catch (...) {
    fclose(file);
    throw;
  }
  done.channels = static_cast<int>(channels);
  done.sample_rate = static_cast<int>(rate);
}

// A 16-bit .wav being read: its format, and the file at its samples.
struct WavFile {
  FILE* file = nullptr;
  UINT32 channels = 0;
  UINT32 rate = 0;
  uint64_t bytes = 0;  // Of samples.
  ~WavFile() {
    if (file) fclose(file);
  }
};

void OpenWav(const std::wstring& path, WavFile& wav) {
  if (_wfopen_s(&wav.file, path.c_str(), L"rb") != 0 || !wav.file) {
    throw std::runtime_error("Opening the .wav failed");
  }
  char head[12];
  if (fread(head, 1, 12, wav.file) != 12 || memcmp(head, "RIFF", 4) ||
      memcmp(head + 8, "WAVE", 4)) {
    throw std::runtime_error("Not a .wav");
  }
  uint16_t bits = 0;
  for (;;) {
    char name[4];
    uint32_t size = 0;
    if (fread(name, 1, 4, wav.file) != 4 || fread(&size, 4, 1, wav.file) != 1) {
      throw std::runtime_error("No samples in the .wav");
    }
    if (!memcmp(name, "fmt ", 4) && size >= 16) {
      uint8_t format[16];
      if (fread(format, 1, 16, wav.file) != 16) {
        throw std::runtime_error("Bad .wav format");
      }
      wav.channels = format[2] | (format[3] << 8);
      memcpy(&wav.rate, format + 4, 4);
      bits = static_cast<uint16_t>(format[14] | (format[15] << 8));
      fseek(wav.file, static_cast<long>(size - 16 + (size & 1)), SEEK_CUR);
    } else if (!memcmp(name, "data", 4)) {
      wav.bytes = size;
      break;
    } else {
      fseek(wav.file, static_cast<long>(size + (size & 1)), SEEK_CUR);
    }
  }
  if (bits != 16 || wav.channels == 0 || wav.rate == 0) {
    throw std::runtime_error("Not a 16-bit .wav");
  }
}

// Encodes the 16-bit .wav at [from] as AAC (192 kbps) in an .m4a at [to],
// a tenth of a second at a time. Media Foundation's AAC encoder takes
// 44.1 or 48 kHz, which is what ToWav gives.
void ToM4a(const std::wstring& from, const std::wstring& to) {
  WavFile wav;
  OpenWav(from, wav);

  winrt::com_ptr<IMFAttributes> attributes;
  Check(MFCreateAttributes(attributes.put(), 1), "Making attributes");
  // [to] may end in ".part": say which container rather than leave it to
  // the name.
  attributes->SetGUID(MF_TRANSCODE_CONTAINERTYPE,
                      MFTranscodeContainerType_MPEG4);
  winrt::com_ptr<IMFSinkWriter> writer;
  Check(MFCreateSinkWriterFromURL(to.c_str(), nullptr, attributes.get(),
                                  writer.put()),
        "Creating the .m4a");

  winrt::com_ptr<IMFMediaType> aac;
  Check(MFCreateMediaType(aac.put()), "Making the AAC type");
  aac->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  aac->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_AAC);
  aac->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  aac->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, wav.rate);
  aac->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, wav.channels);
  aac->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 192000 / 8);
  DWORD stream = 0;
  Check(writer->AddStream(aac.get(), &stream), "Choosing AAC");

  const UINT32 block = wav.channels * 2;
  winrt::com_ptr<IMFMediaType> pcm;
  Check(MFCreateMediaType(pcm.put()), "Making the PCM type");
  pcm->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio);
  pcm->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM);
  pcm->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16);
  pcm->SetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, wav.rate);
  pcm->SetUINT32(MF_MT_AUDIO_NUM_CHANNELS, wav.channels);
  pcm->SetUINT32(MF_MT_AUDIO_BLOCK_ALIGNMENT, block);
  pcm->SetUINT32(MF_MT_AUDIO_AVG_BYTES_PER_SECOND, wav.rate * block);
  Check(writer->SetInputMediaType(stream, pcm.get(), nullptr),
        "Giving it PCM");
  Check(writer->BeginWriting(), "Starting the .m4a");

  const DWORD chunk = (wav.rate / 10) * block;
  uint64_t left = wav.bytes;
  uint64_t frames = 0;
  while (left > 0) {
    winrt::com_ptr<IMFMediaBuffer> buffer;
    Check(MFCreateMemoryBuffer(chunk, buffer.put()), "Making a buffer");
    BYTE* data = nullptr;
    Check(buffer->Lock(&data, nullptr, nullptr), "Locking a buffer");
    size_t want = static_cast<size_t>(left < chunk ? left : chunk);
    size_t got = fread(data, 1, want, wav.file);
    got -= got % block;
    buffer->Unlock();
    if (got == 0) break;  // A cut-off file: keep what there is.
    buffer->SetCurrentLength(static_cast<DWORD>(got));
    left -= got;

    winrt::com_ptr<IMFSample> sample;
    Check(MFCreateSample(sample.put()), "Making a sample");
    sample->AddBuffer(buffer.get());
    const uint64_t count = got / block;
    // In 100 ns units.
    sample->SetSampleTime(static_cast<LONGLONG>(frames * 10000000 / wav.rate));
    sample->SetSampleDuration(
        static_cast<LONGLONG>(count * 10000000 / wav.rate));
    frames += count;
    Check(writer->WriteSample(stream, sample.get()), "Encoding");
  }
  if (frames == 0) throw std::runtime_error("No audio in the .wav");
  Check(writer->Finalize(), "Finishing the .m4a");
}

// Runs on a thread of its own: toWav, or toM4a when [encode].
void Work(std::wstring from, std::wstring to, bool encode, Result result) {
  ::SetThreadPriority(::GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
  Done done;
  done.result = std::move(result);
  winrt::init_apartment(winrt::apartment_type::multi_threaded);
  try {
    if (encode) {
      ToM4a(from, to);
    } else {
      try {
        ToWav(from, to, false, done);
      } catch (const std::exception&) {
        // Some .m4a open fine but give no audio until read as MP4.
        ToWav(from, to, true, done);
      }
    }
  } catch (const std::exception& e) {
    DeleteFileW(to.c_str());
    done.error = e.what();
  }
  winrt::uninit_apartment();
  WPARAM id;
  {
    std::lock_guard<std::mutex> lock(done_lock);
    id = next_id++;
    finished[id] = std::move(done);
  }
  PostMessage(target_window, kDecodeDoneMessage, id, 0);
}

}  // namespace

void RegisterDecodeChannel(flutter::BinaryMessenger* messenger, HWND window) {
  MFStartup(MF_VERSION, MFSTARTUP_LITE);
  target_window = window;
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "offbeat/decode",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, Result result) {
    const bool encode = call.method_name() == "toM4a";
    if (!encode && call.method_name() != "toWav") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    if (!args || !args->count(EncodableValue("from")) ||
        !args->count(EncodableValue("to"))) {
      result->Error("failed", "from and to are needed");
      return;
    }
    const auto& from = std::get<std::string>(args->at(EncodableValue("from")));
    const auto& to = std::get<std::string>(args->at(EncodableValue("to")));
    std::thread(Work, Wide(from), Wide(to), encode, std::move(result))
        .detach();
  });
}

bool HandleDecodeMessage(UINT message, WPARAM wparam) {
  if (message != kDecodeDoneMessage) return false;
  Done done;
  {
    std::lock_guard<std::mutex> lock(done_lock);
    auto it = finished.find(wparam);
    if (it == finished.end()) return true;
    done = std::move(it->second);
    finished.erase(it);
  }
  if (!done.error.empty()) {
    done.result->Error("failed", done.error);
  } else if (done.channels == 0) {
    done.result->Success();  // toM4a
  } else {
    done.result->Success(EncodableValue(EncodableMap{
        {EncodableValue("channels"), EncodableValue(done.channels)},
        {EncodableValue("sampleRate"), EncodableValue(done.sample_rate)},
    }));
  }
  return true;
}
