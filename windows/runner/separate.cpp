#include "separate.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <kiss_fftr.h>
#include <winrt/Windows.AI.MachineLearning.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/base.h>

#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <stdexcept>
#include <string>
#include <thread>
#include <variant>
#include <vector>

using flutter::EncodableMap;
using flutter::EncodableValue;
namespace ml = winrt::Windows::AI::MachineLearning;

namespace {

// The model: UVR-MDX-NET-Inst_HQ_3 (Ultimate Vocal Remover). It reads and
// writes spectrograms of 256 frames x 3072 bins for left and right (real
// and imaginary parts), of a 6144-point FFT every 1024 samples; its output
// is the music without the singer. Values from UVR's model data.
constexpr int kFft = 6144;
constexpr int kHop = 1024;
constexpr int kBins = 3072;  // Of the FFT's 3073; the top one is left out.
constexpr int kFrames = 256;
constexpr int kChunk = kHop * (kFrames - 1);  // Samples per spectrogram.
constexpr int kTrim = kFft / 2;               // Edge of each, not kept.
constexpr int kKept = kChunk - 2 * kTrim;     // Samples kept from each.
constexpr float kCompensate = 1.022f;
constexpr size_t kTensor = size_t{4} * kBins * kFrames;

using Result = std::unique_ptr<flutter::MethodResult<EncodableValue>>;

// What the separating thread hands to the window's thread: progress, or
// the end with its result.
struct Event {
  std::string to;  // The file being made, which Dart knows the song by.
  double fraction = 0;
  Result result;  // Set at the end.
  std::string error;
};

std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;
HWND target_window = nullptr;
std::mutex event_lock;
std::map<WPARAM, Event> events;
WPARAM next_event = 1;

void Post(Event event) {
  WPARAM id;
  {
    std::lock_guard<std::mutex> lock(event_lock);
    id = next_event++;
    events[id] = std::move(event);
  }
  PostMessage(target_window, kSeparateMessage, id, 0);
}

// One song at a time; the session (model loaded on the graphics chip) is
// kept between songs, as loading and warming it up takes seconds.
std::mutex work_lock;
std::optional<ml::LearningModelSession> session;
std::wstring session_model;
std::atomic<int> running_job{0};
std::atomic<int> cancelled_job{0};
std::atomic<int> next_job{1};

ml::LearningModelSession MakeSession(const std::wstring& model, bool gpu) {
  auto loaded = ml::LearningModel::LoadFromFilePath(model);
  ml::LearningModelDevice device(
      gpu ? ml::LearningModelDeviceKind::DirectXHighPerformance
          : ml::LearningModelDeviceKind::Cpu);
  return ml::LearningModelSession(loaded, device);
}

// The session for [model], on the graphics chip if there is one that can.
ml::LearningModelSession& Session(const std::wstring& model) {
  if (!session || session_model != model) {
    session.reset();
    try {
      session = MakeSession(model, true);
    } catch (const winrt::hresult_error&) {
      session = MakeSession(model, false);
    }
    session_model = model;
  }
  return *session;
}

std::vector<float> Evaluate(const std::wstring& model,
                            const std::vector<float>& input) {
  static const std::vector<int64_t> shape{1, 4, kBins, kFrames};
  auto run = [&](ml::LearningModelSession& s) {
    ml::LearningModelBinding binding(s);
    binding.Bind(L"input", ml::TensorFloat::CreateFromArray(shape, input));
    auto outputs = s.Evaluate(binding, L"").Outputs();
    auto view = outputs.Lookup(L"output").as<ml::TensorFloat>()
                    .GetAsVectorView();
    std::vector<float> output(view.Size());
    view.GetMany(0, output);
    return output;
  };
  try {
    return run(Session(model));
  } catch (const winrt::hresult_error&) {
    // The graphics chip gave up (e.g. its driver reset): go on without it.
    session = MakeSession(model, false);
    return run(*session);
  }
}

// kissfft's real FFT both ways, and the Hann window (periodic, as
// torch.hann_window, which the model was trained with).
struct Fft {
  kiss_fftr_cfg forward = kiss_fftr_alloc(kFft, 0, nullptr, nullptr);
  kiss_fftr_cfg inverse = kiss_fftr_alloc(kFft, 1, nullptr, nullptr);
  std::vector<float> window = [] {
    std::vector<float> w(kFft);
    for (int i = 0; i < kFft; ++i) {
      w[i] = 0.5f - 0.5f * std::cos(2.0f * 3.14159265358979f * i / kFft);
    }
    return w;
  }();
  ~Fft() {
    kiss_fftr_free(forward);
    kiss_fftr_free(inverse);
  }
};

// Puts the spectrogram of [wave] (kChunk samples of one side) into
// [tensor] as that side's real and imaginary planes, as torch.stft with
// center=True (mirrored at the ends) would make it.
void Stft(Fft& fft, const float* wave, int side, std::vector<float>& tensor) {
  std::vector<float> frame(kFft);
  std::vector<kiss_fft_cpx> bins(kFft / 2 + 1);
  float* re = tensor.data() + size_t(side * 2) * kBins * kFrames;
  float* im = re + size_t{kBins} * kFrames;
  for (int t = 0; t < kFrames; ++t) {
    for (int i = 0; i < kFft; ++i) {
      int at = t * kHop + i - kFft / 2;
      if (at < 0) at = -at;
      if (at >= kChunk) at = 2 * (kChunk - 1) - at;
      frame[i] = wave[at] * fft.window[i];
    }
    kiss_fftr(fft.forward, frame.data(), bins.data());
    for (int f = 0; f < kBins; ++f) {
      re[size_t(f) * kFrames + t] = bins[f].r;
      im[size_t(f) * kFrames + t] = bins[f].i;
    }
  }
}

// The kKept samples in the middle of one side of the model's output, back
// from a spectrogram to sound (overlap-add, as torch.istft).
void Istft(Fft& fft, const std::vector<float>& tensor, int side,
           float* out) {
  const float* re = tensor.data() + size_t(side * 2) * kBins * kFrames;
  const float* im = re + size_t{kBins} * kFrames;
  std::vector<float> sum(kChunk + kFft), norm(kChunk + kFft);
  std::vector<kiss_fft_cpx> bins(kFft / 2 + 1, kiss_fft_cpx{0, 0});
  std::vector<float> frame(kFft);
  for (int t = 0; t < kFrames; ++t) {
    for (int f = 0; f < kBins; ++f) {
      bins[f] = {re[size_t(f) * kFrames + t], im[size_t(f) * kFrames + t]};
    }
    kiss_fftri(fft.inverse, bins.data(), frame.data());
    for (int i = 0; i < kFft; ++i) {
      const float w = fft.window[i];
      sum[t * kHop + i] += frame[i] / kFft * w;
      norm[t * kHop + i] += w * w;
    }
  }
  for (int n = 0; n < kKept; ++n) {
    const int at = kFft / 2 + kTrim + n;
    out[n] = norm[at] > 1e-8f ? sum[at] / norm[at] : 0;
  }
}

void WriteWav(const std::wstring& path, const std::vector<int16_t>& pcm) {
  FILE* file = nullptr;
  if (_wfopen_s(&file, path.c_str(), L"wb") != 0 || !file) {
    throw std::runtime_error("Creating the .wav failed");
  }
  const uint32_t bytes = static_cast<uint32_t>(pcm.size() * 2);
  const uint32_t riff = 36 + bytes, fmt = 16, rate = 44100;
  const uint32_t byte_rate = rate * 4;
  const uint16_t format = 1, channels = 2, block = 4, bits = 16;
  fwrite("RIFF", 1, 4, file);
  fwrite(&riff, 4, 1, file);
  fwrite("WAVEfmt ", 1, 8, file);
  fwrite(&fmt, 4, 1, file);
  fwrite(&format, 2, 1, file);
  fwrite(&channels, 2, 1, file);
  fwrite(&rate, 4, 1, file);
  fwrite(&byte_rate, 4, 1, file);
  fwrite(&block, 2, 1, file);
  fwrite(&bits, 2, 1, file);
  fwrite("data", 1, 4, file);
  fwrite(&bytes, 4, 1, file);
  const size_t written = fwrite(pcm.data(), 2, pcm.size(), file);
  fclose(file);
  if (written != pcm.size()) throw std::runtime_error("Writing failed");
}

// The song's samples, left and right, from decode.cpp's .wav.
void ReadWav(const std::wstring& path, std::vector<float>& left,
             std::vector<float>& right) {
  FILE* file = nullptr;
  if (_wfopen_s(&file, path.c_str(), L"rb") != 0 || !file) {
    throw std::runtime_error("Opening the song failed");
  }
  // 64-bit: a long song's .wav can pass 2 GB.
  _fseeki64(file, 0, SEEK_END);
  const long long size = _ftelli64(file);
  _fseeki64(file, 44, SEEK_SET);
  std::vector<int16_t> pcm(size > 44 ? static_cast<size_t>((size - 44) / 2)
                                     : 0);
  fread(pcm.data(), 2, pcm.size(), file);
  fclose(file);
  const size_t n = pcm.size() / 2;
  if (n == 0) throw std::runtime_error("No audio found");
  left.resize(n);
  right.resize(n);
  for (size_t i = 0; i < n; ++i) {
    left[i] = pcm[i * 2] / 32768.0f;
    right[i] = pcm[i * 2 + 1] / 32768.0f;
  }
}

// Separates [from] into [to]; [job] is checked for cancelling.
void Separate(const std::wstring& model, const std::wstring& from,
              const std::wstring& to, int job) {
  std::vector<float> left, right;
  ReadWav(from, left, right);
  const size_t n = left.size();
  // Silence before and after, so every part of the song is in the middle
  // of some spectrogram (kept), never at an edge (thrown away).
  const size_t pad = kKept + kTrim - n % kKept;
  const size_t total = kTrim + n + pad;
  const size_t chunks = total / kKept;
  auto padded = [&](const std::vector<float>& side) {
    std::vector<float> p(total, 0.0f);
    std::copy(side.begin(), side.end(), p.begin() + kTrim);
    return p;
  };
  const std::vector<float> sides[2] = {padded(left), padded(right)};
  left.clear();
  right.clear();

  Fft fft;
  std::vector<float> tensor(kTensor);
  std::vector<float> music[2] = {std::vector<float>(chunks * kKept),
                                 std::vector<float>(chunks * kKept)};
  for (size_t c = 0; c < chunks; ++c) {
    if (cancelled_job == job) throw std::runtime_error("cancelled");
    for (int side = 0; side < 2; ++side) {
      Stft(fft, sides[side].data() + c * kKept, side, tensor);
    }
    const std::vector<float> output = Evaluate(model, tensor);
    // A model of another shape would be read past its output.
    if (output.size() < kTensor) {
      throw std::runtime_error("The voice model gave an unexpected result");
    }
    for (int side = 0; side < 2; ++side) {
      Istft(fft, output, side, music[side].data() + c * kKept);
    }
    Post({winrt::to_string(to), double(c + 1) / chunks, nullptr, ""});
  }

  std::vector<int16_t> pcm(n * 2);
  for (size_t i = 0; i < n; ++i) {
    for (int side = 0; side < 2; ++side) {
      const float v = music[side][i] * kCompensate * 32767.0f;
      pcm[i * 2 + side] =
          static_cast<int16_t>(v > 32767 ? 32767 : v < -32768 ? -32768 : v);
    }
  }
  WriteWav(to, pcm);
}

void Run(std::wstring model, std::wstring from, std::wstring to,
         Result result) {
  const int job = next_job++;
  Event end;
  end.result = std::move(result);
  winrt::init_apartment(winrt::apartment_type::multi_threaded);
  {
    std::lock_guard<std::mutex> lock(work_lock);
    running_job = job;
    try {
      Separate(model, from, to, job);
    } catch (const winrt::hresult_error& e) {
      DeleteFileW(to.c_str());
      end.error = winrt::to_string(e.message());
    } catch (const std::exception& e) {
      DeleteFileW(to.c_str());
      end.error = e.what();
    }
    running_job = 0;
  }
  winrt::uninit_apartment();
  end.fraction = 1;
  Post(std::move(end));
}

std::wstring Wide(const std::string& text) {
  return std::wstring(winrt::to_hstring(text));
}

}  // namespace

void RegisterSeparateChannel(flutter::BinaryMessenger* messenger,
                             HWND window) {
  target_window = window;
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "offbeat/separate",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, Result result) {
    if (call.method_name() == "cancel") {
      cancelled_job = running_job.load();
      result->Success();
      return;
    }
    if (call.method_name() == "release") {
      // Frees the model's memory once karaoke is off; waits for no song.
      std::thread([] {
        std::lock_guard<std::mutex> lock(work_lock);
        session.reset();
      }).detach();
      result->Success();
      return;
    }
    if (call.method_name() != "separate") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    for (const char* key : {"model", "from", "to"}) {
      if (!args || !args->count(EncodableValue(key))) {
        result->Error("failed", "model, from and to are needed");
        return;
      }
    }
    auto text = [&](const char* key) {
      return Wide(std::get<std::string>(args->at(EncodableValue(key))));
    };
    std::thread(Run, text("model"), text("from"), text("to"),
                std::move(result))
        .detach();
  });
}

bool HandleSeparateMessage(UINT message, WPARAM wparam, LPARAM) {
  if (message != kSeparateMessage) return false;
  Event event;
  {
    std::lock_guard<std::mutex> lock(event_lock);
    auto it = events.find(wparam);
    if (it == events.end()) return true;
    event = std::move(it->second);
    events.erase(it);
  }
  if (!event.result) {
    channel->InvokeMethod(
        "progress", std::make_unique<EncodableValue>(EncodableMap{
                        {EncodableValue("to"), EncodableValue(event.to)},
                        {EncodableValue("fraction"),
                         EncodableValue(event.fraction)},
                    }));
  } else if (!event.error.empty()) {
    event.result->Error("failed", event.error);
  } else {
    event.result->Success();
  }
  return true;
}
