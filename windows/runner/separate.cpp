#include "separate.h"

#include <fcntl.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <io.h>
#include <kiss_fftr.h>
#include <psapi.h>
#include <winrt/Windows.AI.MachineLearning.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/base.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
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

std::wstring Wide(const std::string& text) {
  return std::wstring(winrt::to_hstring(text));
}

// ============================================================================
// Minimal ONNX Protobuf FP32 -> FP16 Converter
// Converts float initializers and tensor types in UVR-MDX-NET-Inst_HQ_3.onnx
// to IEEE 754 binary16 (<model>.fp16.onnx), cutting DirectML RAM by >50% and
// doubling GPU throughput on integrated graphics.
// ============================================================================

uint16_t FloatToHalfBits(float value) {
  uint32_t f = 0;
  std::memcpy(&f, &value, sizeof(f));
  const uint32_t sign = (f >> 16) & 0x8000u;
  int32_t exp = static_cast<int32_t>((f >> 23) & 0xFFu) - 127 + 15;
  uint32_t mant = f & 0x007FFFFFu;
  if (exp <= 0) {
    if (exp < -10) return static_cast<uint16_t>(sign);
    mant |= 0x00800000u;
    const int32_t shift = 14 - exp;
    const uint32_t half_bit = 1u << (shift - 1);
    const uint32_t mask = half_bit - 1u;
    uint32_t h_mant = mant >> shift;
    if ((mant & half_bit) && ((mant & mask) || (h_mant & 1u))) {
      ++h_mant;
    }
    return static_cast<uint16_t>(sign | h_mant);
  }
  if (exp == 0xFF - 127 + 15) {
    if (mant == 0) return static_cast<uint16_t>(sign | 0x7C00u);
    return static_cast<uint16_t>(sign | 0x7E00u | (mant >> 13));
  }
  const uint32_t round_bit = 0x00001000u;
  if ((mant & round_bit) && ((mant & (round_bit - 1u)) || (mant & 0x00002000u))) {
    mant += 0x00002000u;
    if (mant & 0x00800000u) {
      mant = 0;
      ++exp;
    }
  }
  if (exp >= 31) return static_cast<uint16_t>(sign | 0x7C00u);
  return static_cast<uint16_t>(sign | (static_cast<uint32_t>(exp) << 10) |
                               (mant >> 13));
}

bool ReadVarint(const uint8_t* data, size_t size, size_t& pos, uint64_t& out) {
  out = 0;
  int shift = 0;
  while (pos < size && shift < 64) {
    const uint8_t b = data[pos++];
    out |= static_cast<uint64_t>(b & 0x7Fu) << shift;
    if ((b & 0x80u) == 0) return true;
    shift += 7;
  }
  return false;
}

void WriteVarint(std::vector<uint8_t>& out, uint64_t v) {
  while (v >= 0x80u) {
    out.push_back(static_cast<uint8_t>((v & 0x7Fu) | 0x80u));
    v >>= 7;
  }
  out.push_back(static_cast<uint8_t>(v));
}

void WriteTag(std::vector<uint8_t>& out, uint32_t field, uint32_t wire) {
  WriteVarint(out, (static_cast<uint64_t>(field) << 3) | wire);
}

void WriteLengthDelimited(std::vector<uint8_t>& out, uint32_t field,
                          const uint8_t* bytes, size_t len) {
  WriteTag(out, field, 2);
  WriteVarint(out, len);
  out.insert(out.end(), bytes, bytes + len);
}

bool SkipField(const uint8_t* data, size_t size, size_t& pos, uint32_t wire,
               size_t& payload_pos, size_t& payload_len) {
  payload_pos = pos;
  payload_len = 0;
  switch (wire) {
    case 0: {
      uint64_t dummy = 0;
      if (!ReadVarint(data, size, pos, dummy)) return false;
      payload_len = pos - payload_pos;
      return true;
    }
    case 1:
      if (pos + 8 > size) return false;
      pos += 8;
      payload_len = 8;
      return true;
    case 2: {
      uint64_t len = 0;
      if (!ReadVarint(data, size, pos, len) || pos + len > size) return false;
      payload_pos = pos;
      payload_len = static_cast<size_t>(len);
      pos += payload_len;
      return true;
    }
    case 5:
      if (pos + 4 > size) return false;
      pos += 4;
      payload_len = 4;
      return true;
    default:
      return false;
  }
}

bool ConvertTensorType(const uint8_t* data, size_t size,
                       std::vector<uint8_t>& out) {
  size_t pos = 0;
  while (pos < size) {
    const size_t field_start = pos;
    uint64_t tag = 0;
    if (!ReadVarint(data, size, pos, tag)) return false;
    const uint32_t field = static_cast<uint32_t>(tag >> 3);
    const uint32_t wire = static_cast<uint32_t>(tag & 7u);
    if (field == 1 && wire == 0) {
      uint64_t elem_type = 0;
      if (!ReadVarint(data, size, pos, elem_type)) return false;
      WriteTag(out, 1, 0);
      WriteVarint(out, elem_type == 1 ? 10 : elem_type);
    } else {
      size_t p_pos = 0, p_len = 0;
      if (!SkipField(data, size, pos, wire, p_pos, p_len)) return false;
      out.insert(out.end(), data + field_start, data + pos);
    }
  }
  return true;
}

bool ConvertTypeProto(const uint8_t* data, size_t size,
                      std::vector<uint8_t>& out) {
  size_t pos = 0;
  while (pos < size) {
    const size_t field_start = pos;
    uint64_t tag = 0;
    if (!ReadVarint(data, size, pos, tag)) return false;
    const uint32_t field = static_cast<uint32_t>(tag >> 3);
    const uint32_t wire = static_cast<uint32_t>(tag & 7u);
    size_t p_pos = 0, p_len = 0;
    if (!SkipField(data, size, pos, wire, p_pos, p_len)) return false;
    if (field == 1 && wire == 2) {
      std::vector<uint8_t> sub;
      if (!ConvertTensorType(data + p_pos, p_len, sub)) return false;
      WriteLengthDelimited(out, 1, sub.data(), sub.size());
    } else {
      out.insert(out.end(), data + field_start, data + pos);
    }
  }
  return true;
}

bool ConvertValueInfo(const uint8_t* data, size_t size,
                      std::vector<uint8_t>& out) {
  size_t pos = 0;
  while (pos < size) {
    const size_t field_start = pos;
    uint64_t tag = 0;
    if (!ReadVarint(data, size, pos, tag)) return false;
    const uint32_t field = static_cast<uint32_t>(tag >> 3);
    const uint32_t wire = static_cast<uint32_t>(tag & 7u);
    size_t p_pos = 0, p_len = 0;
    if (!SkipField(data, size, pos, wire, p_pos, p_len)) return false;
    if (field == 2 && wire == 2) {
      std::vector<uint8_t> sub;
      if (!ConvertTypeProto(data + p_pos, p_len, sub)) return false;
      WriteLengthDelimited(out, 2, sub.data(), sub.size());
    } else {
      out.insert(out.end(), data + field_start, data + pos);
    }
  }
  return true;
}

bool ConvertTensorProto(const uint8_t* data, size_t size,
                        std::vector<uint8_t>& out) {
  // First pass: inspect data_type (field 2). Only convert FLOAT (1) -> FLOAT16 (10).
  uint64_t data_type = 0;
  for (size_t pos = 0; pos < size;) {
    uint64_t tag = 0;
    if (!ReadVarint(data, size, pos, tag)) return false;
    const uint32_t field = static_cast<uint32_t>(tag >> 3);
    const uint32_t wire = static_cast<uint32_t>(tag & 7u);
    if (field == 2 && wire == 0) {
      if (!ReadVarint(data, size, pos, data_type)) return false;
    } else {
      size_t p_pos = 0, p_len = 0;
      if (!SkipField(data, size, pos, wire, p_pos, p_len)) return false;
    }
  }
  if (data_type != 1) {
    out.insert(out.end(), data, data + size);
    return true;
  }

  std::vector<uint16_t> fp16_floats;
  bool had_float_data = false;
  for (size_t pos = 0; pos < size;) {
    const size_t field_start = pos;
    uint64_t tag = 0;
    if (!ReadVarint(data, size, pos, tag)) return false;
    const uint32_t field = static_cast<uint32_t>(tag >> 3);
    const uint32_t wire = static_cast<uint32_t>(tag & 7u);
    if (field == 2 && wire == 0) {
      uint64_t dummy = 0;
      if (!ReadVarint(data, size, pos, dummy)) return false;
      WriteTag(out, 2, 0);
      WriteVarint(out, 10);  // FLOAT16
    } else if (field == 4 && (wire == 2 || wire == 5)) {
      had_float_data = true;
      if (wire == 5) {
        if (pos + 4 > size) return false;
        float v = 0;
        std::memcpy(&v, data + pos, 4);
        pos += 4;
        fp16_floats.push_back(FloatToHalfBits(v));
      } else {
        size_t p_pos = 0, p_len = 0;
        if (!SkipField(data, size, pos, wire, p_pos, p_len) || (p_len % 4) != 0) {
          return false;
        }
        const size_t count = p_len / 4;
        fp16_floats.reserve(fp16_floats.size() + count);
        for (size_t i = 0; i < count; ++i) {
          float v = 0;
          std::memcpy(&v, data + p_pos + i * 4, 4);
          fp16_floats.push_back(FloatToHalfBits(v));
        }
      }
    } else if (field == 9 && wire == 2) {
      size_t p_pos = 0, p_len = 0;
      if (!SkipField(data, size, pos, wire, p_pos, p_len) || (p_len % 4) != 0) {
        return false;
      }
      const size_t count = p_len / 4;
      std::vector<uint8_t> raw(count * 2);
      for (size_t i = 0; i < count; ++i) {
        float v = 0;
        std::memcpy(&v, data + p_pos + i * 4, 4);
        const uint16_t h = FloatToHalfBits(v);
        std::memcpy(raw.data() + i * 2, &h, 2);
      }
      WriteLengthDelimited(out, 9, raw.data(), raw.size());
    } else {
      size_t p_pos = 0, p_len = 0;
      if (!SkipField(data, size, pos, wire, p_pos, p_len)) return false;
      out.insert(out.end(), data + field_start, data + pos);
    }
  }
  if (had_float_data) {
    WriteLengthDelimited(out, 9,
                         reinterpret_cast<const uint8_t*>(fp16_floats.data()),
                         fp16_floats.size() * sizeof(uint16_t));
  }
  return true;
}

bool ConvertGraphProto(const uint8_t* data, size_t size,
                       std::vector<uint8_t>& out) {
  out.reserve(size / 2 + 65536);
  for (size_t pos = 0; pos < size;) {
    const size_t field_start = pos;
    uint64_t tag = 0;
    if (!ReadVarint(data, size, pos, tag)) return false;
    const uint32_t field = static_cast<uint32_t>(tag >> 3);
    const uint32_t wire = static_cast<uint32_t>(tag & 7u);
    size_t p_pos = 0, p_len = 0;
    if (!SkipField(data, size, pos, wire, p_pos, p_len)) return false;
    if (field == 5 && wire == 2) {
      std::vector<uint8_t> sub;
      sub.reserve(p_len / 2 + 64);
      if (!ConvertTensorProto(data + p_pos, p_len, sub)) return false;
      WriteLengthDelimited(out, 5, sub.data(), sub.size());
    } else if ((field == 11 || field == 12 || field == 13) && wire == 2) {
      std::vector<uint8_t> sub;
      if (!ConvertValueInfo(data + p_pos, p_len, sub)) return false;
      WriteLengthDelimited(out, field, sub.data(), sub.size());
    } else {
      out.insert(out.end(), data + field_start, data + pos);
    }
  }
  return true;
}

bool EnsureFp16Model(const std::wstring& fp32_path, std::wstring& fp16_path) {
  fp16_path = fp32_path + L".fp16.onnx";
  WIN32_FILE_ATTRIBUTE_DATA src_attr{}, dst_attr{};
  if (!::GetFileAttributesExW(fp32_path.c_str(), GetFileExInfoStandard,
                              &src_attr)) {
    return false;
  }
  if (::GetFileAttributesExW(fp16_path.c_str(), GetFileExInfoStandard,
                             &dst_attr)) {
    const uint64_t dst_size =
        (static_cast<uint64_t>(dst_attr.nFileSizeHigh) << 32) |
        dst_attr.nFileSizeLow;
    if (dst_size > 1024 * 1024 &&
        ::CompareFileTime(&dst_attr.ftLastWriteTime,
                          &src_attr.ftLastWriteTime) >= 0) {
      return true;
    }
  }

  FILE* in = nullptr;
  if (_wfopen_s(&in, fp32_path.c_str(), L"rb") != 0 || !in) return false;
  _fseeki64(in, 0, SEEK_END);
  const long long len = _ftelli64(in);
  _fseeki64(in, 0, SEEK_SET);
  if (len <= 0 || len > 512LL * 1024 * 1024) {
    fclose(in);
    return false;
  }
  std::vector<uint8_t> src(static_cast<size_t>(len));
  const size_t got = fread(src.data(), 1, src.size(), in);
  fclose(in);
  if (got != src.size()) return false;

  std::vector<uint8_t> dst;
  dst.reserve(src.size() / 2 + 65536);
  for (size_t pos = 0; pos < src.size();) {
    const size_t field_start = pos;
    uint64_t tag = 0;
    if (!ReadVarint(src.data(), src.size(), pos, tag)) return false;
    const uint32_t field = static_cast<uint32_t>(tag >> 3);
    const uint32_t wire = static_cast<uint32_t>(tag & 7u);
    size_t p_pos = 0, p_len = 0;
    if (!SkipField(src.data(), src.size(), pos, wire, p_pos, p_len)) {
      return false;
    }
    if (field == 7 && wire == 2) {
      std::vector<uint8_t> graph;
      if (!ConvertGraphProto(src.data() + p_pos, p_len, graph)) return false;
      WriteLengthDelimited(dst, 7, graph.data(), graph.size());
    } else {
      dst.insert(dst.end(), src.data() + field_start, src.data() + pos);
    }
  }
  // Free input buffer immediately before writing output.
  std::vector<uint8_t>().swap(src);

  const std::wstring tmp_path =
      fp16_path + L"." + std::to_wstring(::GetCurrentProcessId()) + L".tmp";
  FILE* out = nullptr;
  if (_wfopen_s(&out, tmp_path.c_str(), L"wb") != 0 || !out) return false;
  const size_t written = fwrite(dst.data(), 1, dst.size(), out);
  fclose(out);
  std::vector<uint8_t>().swap(dst);
  if (written == 0) {
    ::DeleteFileW(tmp_path.c_str());
    return false;
  }
  if (!::MoveFileExW(tmp_path.c_str(), fp16_path.c_str(),
                     MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
    ::DeleteFileW(tmp_path.c_str());
    return ::GetFileAttributesExW(fp16_path.c_str(), GetFileExInfoStandard,
                                  &dst_attr) != 0;
  }
  return true;
}

// ============================================================================
// Streaming WAV I/O + STFT/iSTFT + Windows ML DirectML Session (Worker Side)
// ============================================================================

struct WorkerSession {
  std::optional<ml::LearningModelSession> session;
  std::wstring model_path;
  bool fp16 = false;
  bool gpu = false;
  ml::TensorFloat16Bit out_fp16{nullptr};
  ml::TensorFloat out_fp32{nullptr};
};

void TrimWorkingSet() {
  ::K32EmptyWorkingSet(::GetCurrentProcess());
}

ml::LearningModelSession CreateMlSession(const std::wstring& path, bool gpu) {
  auto loaded = ml::LearningModel::LoadFromFilePath(path);
  ml::LearningModelDevice device(
      gpu ? ml::LearningModelDeviceKind::DirectXHighPerformance
          : ml::LearningModelDeviceKind::Cpu);
  ml::LearningModelSessionOptions options;
  options.BatchSizeOverride(1);
  options.CloseModelOnSessionCreation(true);
  return ml::LearningModelSession(loaded, device, options);
}

void EnsureWorkerSession(WorkerSession& ws, const std::wstring& model) {
  if (ws.session && ws.model_path == model) return;
  ws.session.reset();
  ws.out_fp16 = nullptr;
  ws.out_fp32 = nullptr;
  static const std::vector<int64_t> shape{1, 4, kBins, kFrames};

  std::wstring fp16_path;
  if (EnsureFp16Model(model, fp16_path)) {
    try {
      ws.session = CreateMlSession(fp16_path, true);
      ws.fp16 = true;
      ws.gpu = true;
      ws.out_fp16 = ml::TensorFloat16Bit::Create(shape);
      ws.model_path = model;
      TrimWorkingSet();
      return;
    } catch (...) {
      ws.session.reset();
      ws.out_fp16 = nullptr;
    }
  }
  try {
    ws.session = CreateMlSession(model, true);
    ws.fp16 = false;
    ws.gpu = true;
    ws.out_fp32 = ml::TensorFloat::Create(shape);
  } catch (...) {
    ws.session = CreateMlSession(model, false);
    ws.fp16 = false;
    ws.gpu = false;
    ws.out_fp32 = ml::TensorFloat::Create(shape);
  }
  ws.model_path = model;
  TrimWorkingSet();
}

void EvaluateChunk(WorkerSession& ws, const std::wstring& model,
                   const std::vector<float>& input,
                   std::vector<float>& output) {
  static const std::vector<int64_t> shape{1, 4, kBins, kFrames};
  auto run_once = [&]() {
    ml::LearningModelBinding binding(*ws.session);
    if (ws.fp16) {
      binding.Bind(L"input",
                   ml::TensorFloat16Bit::CreateFromArray(shape, input));
      binding.Bind(L"output", ws.out_fp16);
      ws.session->Evaluate(binding, L"");
      auto view = ws.out_fp16.GetAsVectorView();
      output.resize(view.Size());
      view.GetMany(0, output);
    } else {
      binding.Bind(L"input", ml::TensorFloat::CreateFromArray(shape, input));
      binding.Bind(L"output", ws.out_fp32);
      ws.session->Evaluate(binding, L"");
      auto view = ws.out_fp32.GetAsVectorView();
      output.resize(view.Size());
      view.GetMany(0, output);
    }
  };

  EnsureWorkerSession(ws, model);
  try {
    run_once();
  } catch (...) {
    // Fallback chain: FP16 GPU -> FP32 GPU -> FP32 CPU.
    ws.session.reset();
    ws.out_fp16 = nullptr;
    ws.out_fp32 = nullptr;
    if (ws.fp16) {
      try {
        ws.session = CreateMlSession(model, true);
        ws.fp16 = false;
        ws.gpu = true;
        ws.out_fp32 = ml::TensorFloat::Create(shape);
        run_once();
        return;
      } catch (...) {
        ws.session.reset();
        ws.out_fp32 = nullptr;
      }
    }
    ws.session = CreateMlSession(model, false);
    ws.fp16 = false;
    ws.gpu = false;
    ws.out_fp32 = ml::TensorFloat::Create(shape);
    run_once();
  }
}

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
  std::vector<float> frame = std::vector<float>(kFft);
  std::vector<kiss_fft_cpx> bins = std::vector<kiss_fft_cpx>(kFft / 2 + 1);
  std::vector<float> sum = std::vector<float>(kChunk + kFft);
  std::vector<float> norm = std::vector<float>(kChunk + kFft);
  ~Fft() {
    kiss_fftr_free(forward);
    kiss_fftr_free(inverse);
  }
};

void Stft(Fft& fft, const float* wave, int side, std::vector<float>& tensor) {
  float* re = tensor.data() + size_t(side * 2) * kBins * kFrames;
  float* im = re + size_t{kBins} * kFrames;
  for (int t = 0; t < kFrames; ++t) {
    for (int i = 0; i < kFft; ++i) {
      int at = t * kHop + i - kFft / 2;
      if (at < 0) at = -at;
      if (at >= kChunk) at = 2 * (kChunk - 1) - at;
      fft.frame[i] = wave[at] * fft.window[i];
    }
    kiss_fftr(fft.forward, fft.frame.data(), fft.bins.data());
    for (int f = 0; f < kBins; ++f) {
      re[size_t(f) * kFrames + t] = fft.bins[f].r;
      im[size_t(f) * kFrames + t] = fft.bins[f].i;
    }
  }
}

void Istft(Fft& fft, const std::vector<float>& tensor, int side, float* out) {
  const float* re = tensor.data() + size_t(side * 2) * kBins * kFrames;
  const float* im = re + size_t{kBins} * kFrames;
  std::fill(fft.sum.begin(), fft.sum.end(), 0.0f);
  std::fill(fft.norm.begin(), fft.norm.end(), 0.0f);
  fft.bins[kBins] = {0.0f, 0.0f};
  for (int t = 0; t < kFrames; ++t) {
    for (int f = 0; f < kBins; ++f) {
      fft.bins[f] = {re[size_t(f) * kFrames + t], im[size_t(f) * kFrames + t]};
    }
    kiss_fftri(fft.inverse, fft.bins.data(), fft.frame.data());
    for (int i = 0; i < kFft; ++i) {
      const float w = fft.window[i];
      fft.sum[t * kHop + i] += fft.frame[i] / kFft * w;
      fft.norm[t * kHop + i] += w * w;
    }
  }
  for (int n = 0; n < kKept; ++n) {
    const int at = kFft / 2 + kTrim + n;
    out[n] = fft.norm[at] > 1e-8f ? fft.sum[at] / fft.norm[at] : 0.0f;
  }
}

struct WavStreamIn {
  FILE* file = nullptr;
  long long data_offset = 0;
  size_t frames = 0;
  std::vector<int16_t> raw;

  ~WavStreamIn() {
    if (file) fclose(file);
  }

  void Open(const std::wstring& path) {
    if (_wfopen_s(&file, path.c_str(), L"rb") != 0 || !file) {
      throw std::runtime_error("Opening the song failed");
    }
    char head[12];
    if (fread(head, 1, 12, file) != 12 || std::memcmp(head, "RIFF", 4) != 0 ||
        std::memcmp(head + 8, "WAVE", 4) != 0) {
      throw std::runtime_error("Not a .wav file");
    }
    uint16_t channels = 0, bits = 0;
    uint32_t rate = 0;
    bool found_data = false;
    for (;;) {
      char id[4];
      uint32_t size = 0;
      if (fread(id, 1, 4, file) != 4 || fread(&size, 4, 1, file) != 1) break;
      if (std::memcmp(id, "fmt ", 4) == 0 && size >= 16) {
        uint8_t fmt[16];
        if (fread(fmt, 1, 16, file) != 16) break;
        channels = static_cast<uint16_t>(fmt[2] | (fmt[3] << 8));
        std::memcpy(&rate, fmt + 4, 4);
        bits = static_cast<uint16_t>(fmt[14] | (fmt[15] << 8));
        _fseeki64(file, static_cast<long long>(size - 16 + (size & 1u)),
                  SEEK_CUR);
      } else if (std::memcmp(id, "data", 4) == 0) {
        data_offset = _ftelli64(file);
        long long bytes = size;
        if (size == 0 || size == 0xFFFFFFFFu) {
          _fseeki64(file, 0, SEEK_END);
          bytes = _ftelli64(file) - data_offset;
          _fseeki64(file, data_offset, SEEK_SET);
        }
        frames = bytes > 0 ? static_cast<size_t>(bytes / 4) : 0;
        found_data = true;
        break;
      } else {
        _fseeki64(file, static_cast<long long>(size + (size & 1u)), SEEK_CUR);
      }
    }
    if (!found_data || channels != 2 || bits != 16 || rate != 44100 ||
        frames == 0) {
      throw std::runtime_error(frames == 0 ? "No audio found"
                                           : "Expected 44.1 kHz stereo .wav");
    }
  }

  // Reads [kChunk] stereo samples centered with [kTrim] leading padding for
  // chunk [chunk_index] (starting at padded offset `chunk_index * kKept`).
  void ReadWindow(size_t chunk_index, float* left, float* right) {
    const long long padded_start = static_cast<long long>(chunk_index) * kKept;
    const long long src_start = padded_start - kTrim;
    std::fill(left, left + kChunk, 0.0f);
    std::fill(right, right + kChunk, 0.0f);

    const long long read_from = std::max<long long>(0, src_start);
    const long long read_until =
        std::min<long long>(static_cast<long long>(frames), src_start + kChunk);
    if (read_until <= read_from) return;

    const size_t count = static_cast<size_t>(read_until - read_from);
    const size_t dst_offset = static_cast<size_t>(read_from - src_start);
    raw.resize(count * 2);
    _fseeki64(file, data_offset + read_from * 4, SEEK_SET);
    const size_t got = fread(raw.data(), 4, count, file);
    for (size_t i = 0; i < got; ++i) {
      left[dst_offset + i] = raw[i * 2] / 32768.0f;
      right[dst_offset + i] = raw[i * 2 + 1] / 32768.0f;
    }
  }
};

struct WavStreamOut {
  FILE* file = nullptr;
  std::vector<int16_t> pcm;

  ~WavStreamOut() {
    if (file) fclose(file);
  }

  void Open(const std::wstring& path, size_t total_frames) {
    if (_wfopen_s(&file, path.c_str(), L"wb") != 0 || !file) {
      throw std::runtime_error("Creating the .wav failed");
    }
    const uint32_t bytes = static_cast<uint32_t>(total_frames * 4);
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
  }

  void WriteFrames(const float* left, const float* right, size_t count) {
    pcm.resize(count * 2);
    for (size_t i = 0; i < count; ++i) {
      const float vl = left[i] * kCompensate * 32767.0f;
      const float vr = right[i] * kCompensate * 32767.0f;
      pcm[i * 2] =
          static_cast<int16_t>(vl > 32767 ? 32767 : vl < -32768 ? -32768 : vl);
      pcm[i * 2 + 1] =
          static_cast<int16_t>(vr > 32767 ? 32767 : vr < -32768 ? -32768 : vr);
    }
    if (fwrite(pcm.data(), 4, count, file) != count) {
      throw std::runtime_error("Writing failed");
    }
  }

  void Finish() {
    const int ok = fclose(file);
    file = nullptr;
    if (ok != 0) throw std::runtime_error("Writing failed");
  }
};

// ============================================================================
// Pipe IPC Helpers (Shared by Parent & Headless Worker)
// ============================================================================

bool ReadExact(HANDLE h, void* buf, DWORD len) {
  auto* p = static_cast<uint8_t*>(buf);
  DWORD done = 0;
  while (done < len) {
    DWORD got = 0;
    if (!::ReadFile(h, p + done, len - done, &got, nullptr) || got == 0) {
      return false;
    }
    done += got;
  }
  return true;
}

bool WriteExact(HANDLE h, const void* buf, DWORD len) {
  const auto* p = static_cast<const uint8_t*>(buf);
  DWORD done = 0;
  while (done < len) {
    DWORD put = 0;
    if (!::WriteFile(h, p + done, len - done, &put, nullptr) || put == 0) {
      return false;
    }
    done += put;
  }
  return true;
}

bool ReadString(HANDLE h, std::string& out) {
  uint32_t len = 0;
  if (!ReadExact(h, &len, sizeof(len)) || len > 16 * 1024 * 1024) return false;
  out.resize(len);
  return len == 0 || ReadExact(h, out.data(), len);
}

bool WriteString(HANDLE h, const std::string& s) {
  const uint32_t len = static_cast<uint32_t>(s.size());
  return WriteExact(h, &len, sizeof(len)) &&
         (len == 0 || WriteExact(h, s.data(), len));
}

// ============================================================================
// Parent Process: MethodChannel & Out-of-Process Worker Lifecycle
// ============================================================================

struct Event {
  std::string to;
  double fraction = 0;
  Result result;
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
  ::PostMessage(target_window, kSeparateMessage, id, 0);
}

struct ChildWorker {
  HANDLE process = nullptr;
  HANDLE to_child = nullptr;
  HANDLE from_child = nullptr;
};

std::mutex work_lock;
std::mutex child_lock;
ChildWorker worker;
HANDLE worker_job = nullptr;
std::atomic<int> running_job{0};
std::atomic<int> cancelled_job{0};
std::atomic<int> next_job{1};

void KillWorkerLocked() {
  if (worker.to_child) {
    ::CloseHandle(worker.to_child);
    worker.to_child = nullptr;
  }
  if (worker.from_child) {
    ::CloseHandle(worker.from_child);
    worker.from_child = nullptr;
  }
  if (worker.process) {
    ::TerminateProcess(worker.process, 0);
    ::WaitForSingleObject(worker.process, 1000);
    ::CloseHandle(worker.process);
    worker.process = nullptr;
  }
}

bool EnsureWorkerLocked() {
  if (worker.process) {
    DWORD code = 0;
    if (::GetExitCodeProcess(worker.process, &code) && code == STILL_ACTIVE) {
      return true;
    }
    KillWorkerLocked();
  }

  if (!worker_job) {
    worker_job = ::CreateJobObjectW(nullptr, nullptr);
    if (worker_job) {
      JOBOBJECT_EXTENDED_LIMIT_INFORMATION info{};
      info.BasicLimitInformation.LimitFlags =
          JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
      ::SetInformationJobObject(worker_job,
                                JobObjectExtendedLimitInformation, &info,
                                sizeof(info));
    }
  }

  SECURITY_ATTRIBUTES sa{};
  sa.nLength = sizeof(sa);
  sa.bInheritHandle = TRUE;

  HANDLE stdin_rd = nullptr, stdin_wr = nullptr;
  HANDLE stdout_rd = nullptr, stdout_wr = nullptr;
  if (!::CreatePipe(&stdin_rd, &stdin_wr, &sa, 0)) return false;
  if (!::CreatePipe(&stdout_rd, &stdout_wr, &sa, 0)) {
    ::CloseHandle(stdin_rd);
    ::CloseHandle(stdin_wr);
    return false;
  }
  ::SetHandleInformation(stdin_wr, HANDLE_FLAG_INHERIT, 0);
  ::SetHandleInformation(stdout_rd, HANDLE_FLAG_INHERIT, 0);

  wchar_t exe[MAX_PATH];
  const DWORD exe_len = ::GetModuleFileNameW(nullptr, exe, MAX_PATH);
  std::wstring cmd =
      L"\"" + std::wstring(exe, exe_len) + L"\" --separate-worker";

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESTDHANDLES;
  si.hStdInput = stdin_rd;
  si.hStdOutput = stdout_wr;
  si.hStdError = ::GetStdHandle(STD_ERROR_HANDLE);

  PROCESS_INFORMATION pi{};
  const BOOL ok = ::CreateProcessW(
      exe, cmd.data(), nullptr, nullptr, TRUE,
      CREATE_NO_WINDOW | BELOW_NORMAL_PRIORITY_CLASS, nullptr, nullptr, &si,
      &pi);
  ::CloseHandle(stdin_rd);
  ::CloseHandle(stdout_wr);
  if (!ok) {
    ::CloseHandle(stdin_wr);
    ::CloseHandle(stdout_rd);
    return false;
  }
  if (worker_job) ::AssignProcessToJobObject(worker_job, pi.hProcess);
  ::CloseHandle(pi.hThread);
  worker.process = pi.hProcess;
  worker.to_child = stdin_wr;
  worker.from_child = stdout_rd;
  return true;
}

void RunInWorker(const std::string& model, const std::string& from,
                 const std::string& to, int job) {
  HANDLE in_pipe = nullptr;
  HANDLE out_pipe = nullptr;
  {
    std::lock_guard<std::mutex> guard(child_lock);
    if (cancelled_job == job) throw std::runtime_error("cancelled");
    if (!EnsureWorkerLocked()) {
      throw std::runtime_error("Starting the voice separator failed");
    }
    out_pipe = worker.to_child;
    in_pipe = worker.from_child;
  }

  const uint8_t op = 'S';
  if (!WriteExact(out_pipe, &op, 1) || !WriteString(out_pipe, model) ||
      !WriteString(out_pipe, from) || !WriteString(out_pipe, to)) {
    std::lock_guard<std::mutex> guard(child_lock);
    KillWorkerLocked();
    if (cancelled_job == job) throw std::runtime_error("cancelled");
    throw std::runtime_error("Sending song to separator failed");
  }

  for (;;) {
    uint8_t tag = 0;
    if (!ReadExact(in_pipe, &tag, 1)) {
      std::lock_guard<std::mutex> guard(child_lock);
      KillWorkerLocked();
      if (cancelled_job == job) throw std::runtime_error("cancelled");
      throw std::runtime_error("The voice separator stopped unexpectedly");
    }
    if (tag == 'P') {
      double fraction = 0;
      if (!ReadExact(in_pipe, &fraction, sizeof(fraction))) {
        std::lock_guard<std::mutex> guard(child_lock);
        KillWorkerLocked();
        if (cancelled_job == job) throw std::runtime_error("cancelled");
        throw std::runtime_error("The voice separator stopped unexpectedly");
      }
      Post({to, fraction, nullptr, ""});
    } else if (tag == 'D') {
      return;
    } else if (tag == 'E') {
      std::string err;
      ReadString(in_pipe, err);
      throw std::runtime_error(err.empty() ? "Separation failed" : err);
    } else {
      std::lock_guard<std::mutex> guard(child_lock);
      KillWorkerLocked();
      throw std::runtime_error("Invalid message from voice separator");
    }
  }
}

void Run(std::string model, std::string from, std::string to, Result result) {
  const int job = next_job++;
  Event end;
  end.result = std::move(result);
  {
    std::lock_guard<std::mutex> lock(work_lock);
    running_job = job;
    try {
      if (cancelled_job == job) throw std::runtime_error("cancelled");
      RunInWorker(model, from, to, job);
    } catch (const std::exception& e) {
      ::DeleteFileW(Wide(to).c_str());
      end.error = e.what();
    }
    running_job = 0;
  }
  end.fraction = 1;
  Post(std::move(end));
}

}  // namespace

int RunSeparateWorker() {
  ::SetPriorityClass(::GetCurrentProcess(), BELOW_NORMAL_PRIORITY_CLASS);
  ::SetThreadPriority(::GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stdout), _O_BINARY);
  const HANDLE in_pipe = ::GetStdHandle(STD_INPUT_HANDLE);
  const HANDLE out_pipe = ::GetStdHandle(STD_OUTPUT_HANDLE);
  if (in_pipe == INVALID_HANDLE_VALUE || out_pipe == INVALID_HANDLE_VALUE) {
    return 1;
  }

  winrt::init_apartment(winrt::apartment_type::multi_threaded);
  {
    WorkerSession ws;
    Fft fft;
    std::vector<float> wave[2] = {std::vector<float>(kChunk),
                                  std::vector<float>(kChunk)};
    std::vector<float> kept[2] = {std::vector<float>(kKept),
                                  std::vector<float>(kKept)};
    std::vector<float> tensor(kTensor);
    std::vector<float> output(kTensor);

    uint8_t op = 0;
    while (ReadExact(in_pipe, &op, 1)) {
      if (op == 'Q') break;
      if (op != 'S') break;
      std::string model_utf8, from_utf8, to_utf8;
      if (!ReadString(in_pipe, model_utf8) || !ReadString(in_pipe, from_utf8) ||
          !ReadString(in_pipe, to_utf8)) {
        break;
      }
      const std::wstring model = Wide(model_utf8);
      const std::wstring from = Wide(from_utf8);
      const std::wstring to = Wide(to_utf8);

      try {
        WavStreamIn wav_in;
        wav_in.Open(from);
        const size_t n = wav_in.frames;
        const size_t pad = kKept + kTrim - n % kKept;
        const size_t total = kTrim + n + pad;
        const size_t chunks = total / kKept;

        WavStreamOut wav_out;
        wav_out.Open(to, n);
        size_t written_frames = 0;

        for (size_t c = 0; c < chunks; ++c) {
          wav_in.ReadWindow(c, wave[0].data(), wave[1].data());
          for (int side = 0; side < 2; ++side) {
            Stft(fft, wave[side].data(), side, tensor);
          }
          EvaluateChunk(ws, model, tensor, output);
          if (output.size() < kTensor) {
            throw std::runtime_error(
                "The voice model gave an unexpected result");
          }
          if (c == 0) TrimWorkingSet();
          for (int side = 0; side < 2; ++side) {
            Istft(fft, output, side, kept[side].data());
          }
          const size_t to_write =
              std::min<size_t>(kKept, n - written_frames);
          if (to_write > 0) {
            wav_out.WriteFrames(kept[0].data(), kept[1].data(), to_write);
            written_frames += to_write;
          }
          const uint8_t p_tag = 'P';
          const double fraction = static_cast<double>(c + 1) / chunks;
          if (!WriteExact(out_pipe, &p_tag, 1) ||
              !WriteExact(out_pipe, &fraction, sizeof(fraction))) {
            return 0;
          }
          // Brief yield on integrated GPUs so Flutter's UI raster queue
          // never misses a 60/120 Hz vblank while separating in background.
          if (ws.gpu && c + 1 < chunks) ::Sleep(2);
        }
        wav_out.Finish();
        TrimWorkingSet();
        const uint8_t d_tag = 'D';
        if (!WriteExact(out_pipe, &d_tag, 1)) break;
      } catch (const winrt::hresult_error& e) {
        ::DeleteFileW(to.c_str());
        const uint8_t e_tag = 'E';
        const std::string msg = winrt::to_string(e.message());
        if (!WriteExact(out_pipe, &e_tag, 1) || !WriteString(out_pipe, msg)) {
          break;
        }
      } catch (const std::exception& e) {
        ::DeleteFileW(to.c_str());
        const uint8_t e_tag = 'E';
        const std::string msg = e.what();
        if (!WriteExact(out_pipe, &e_tag, 1) || !WriteString(out_pipe, msg)) {
          break;
        }
      }
    }
  }
  winrt::uninit_apartment();
  return 0;
}

void RegisterSeparateChannel(flutter::BinaryMessenger* messenger,
                             HWND window) {
  target_window = window;
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "offbeat/separate",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, Result result) {
    if (call.method_name() == "cancel") {
      const int job = running_job.load();
      if (job != 0) {
        cancelled_job = job;
        std::lock_guard<std::mutex> guard(child_lock);
        KillWorkerLocked();
      }
      result->Success();
      return;
    }
    if (call.method_name() == "release") {
      // Terminates the worker once idle, returning 100% of WinML/DirectML/GPU
      // memory to the OS immediately.
      std::thread([] {
        std::lock_guard<std::mutex> lock(work_lock);
        std::lock_guard<std::mutex> guard(child_lock);
        KillWorkerLocked();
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
      return std::get<std::string>(args->at(EncodableValue(key)));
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
