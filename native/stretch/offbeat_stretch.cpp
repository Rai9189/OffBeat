// Natural vocals: shifts the pitch and/or formants of a 16-bit .wav into
// another 16-bit .wav, using Signalsmith Stretch (MIT). Called from Dart
// through dart:ffi (lib/services/natural_vocals.dart), on Android and
// Windows alike.
//
// The song is read and written a little at a time, so a whole song never
// sits in memory. The result is then brought back to the loudness of the
// original, since the shifted sound comes out a few dB quieter.

#include "signalsmith-stretch.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#define OB_EXPORT extern "C" __declspec(dllexport)
#else
#define OB_EXPORT extern "C" __attribute__((visibility("default")))
#endif

namespace {

// What ob_shift_wav returns.
constexpr int kDone = 0;
constexpr int kCancelled = 1;
constexpr int kCantRead = -1;
constexpr int kNotWav = -2;
constexpr int kCantWrite = -3;
constexpr int kTooShort = -4;

// Frames handed to the stretcher at a time.
constexpr int kChunk = 4096;

FILE *OpenFile(const char *utf8_path, const char *mode) {
#ifdef _WIN32
  // Song and folder names can be in any script: open by UTF-16 path.
  auto wide = [](const char *text) {
    int n = MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
    std::wstring out(n > 0 ? n : 1, L'\0');
    if (n > 0) MultiByteToWideChar(CP_UTF8, 0, text, -1, &out[0], n);
    return out;
  };
  FILE *file = nullptr;
  if (_wfopen_s(&file, wide(utf8_path).c_str(), wide(mode).c_str()) != 0) {
    return nullptr;
  }
  return file;
#else
  return std::fopen(utf8_path, mode);
#endif
}

uint32_t Le32(const uint8_t *b) {
  return b[0] | (b[1] << 8) | (b[2] << 16) | (uint32_t(b[3]) << 24);
}
uint16_t Le16(const uint8_t *b) { return uint16_t(b[0] | (b[1] << 8)); }
void PutLe32(uint8_t *b, uint32_t v) {
  for (int i = 0; i < 4; ++i) b[i] = uint8_t(v >> (8 * i));
}
void PutLe16(uint8_t *b, uint16_t v) {
  b[0] = uint8_t(v);
  b[1] = uint8_t(v >> 8);
}

// A 16-bit PCM .wav, read from the start of its samples onwards.
struct WavIn {
  FILE *file = nullptr;
  int channels = 0;
  int sample_rate = 0;
  int64_t frames = 0;  // In the file.
  int64_t read = 0;    // Handed out so far, silence past the end included.
  std::vector<int16_t> raw;

  ~WavIn() {
    if (file) std::fclose(file);
  }

  // 0, or why it can't be read.
  int Open(const char *path) {
    file = OpenFile(path, "rb");
    if (!file) return kCantRead;
    uint8_t head[12];
    if (std::fread(head, 1, 12, file) != 12 || std::memcmp(head, "RIFF", 4) ||
        std::memcmp(head + 8, "WAVE", 4)) {
      return kNotWav;
    }
    bool have_format = false;
    for (;;) {
      uint8_t chunk[8];
      if (std::fread(chunk, 1, 8, file) != 8) return kNotWav;
      uint32_t size = Le32(chunk + 4);
      if (!std::memcmp(chunk, "fmt ", 4)) {
        uint8_t format[16];
        if (size < 16 || std::fread(format, 1, 16, file) != 16) return kNotWav;
        uint16_t tag = Le16(format);
        channels = Le16(format + 2);
        sample_rate = int(Le32(format + 4));
        uint16_t bits = Le16(format + 14);
        // 1 is plain PCM; 0xFFFE (extensible) is PCM too for 16 bits.
        if ((tag != 1 && tag != 0xFFFE) || bits != 16 || channels < 1 ||
            channels > 8 || sample_rate < 8000) {
          return kNotWav;
        }
        have_format = true;
        if (std::fseek(file, long(size - 16 + (size & 1)), SEEK_CUR)) {
          return kNotWav;
        }
      } else if (!std::memcmp(chunk, "data", 4)) {
        if (!have_format) return kNotWav;
        int64_t bytes = size;
        // Some writers leave the size unset when they stream: read to the end.
        long here = std::ftell(file);
        if (size == 0 || size == 0xFFFFFFFF) {
          std::fseek(file, 0, SEEK_END);
          bytes = std::ftell(file) - here;
          std::fseek(file, here, SEEK_SET);
        }
        frames = bytes / (2 * channels);
        return 0;
      } else if (std::fseek(file, long(size + (size & 1)), SEEK_CUR)) {
        return kNotWav;
      }
    }
  }

  // The next [count] frames as floats, one buffer per channel; silence
  // once the file has run out.
  void Next(std::vector<std::vector<float>> &into, int count) {
    int64_t left = std::max<int64_t>(frames - read, 0);
    int from_file = int(std::min<int64_t>(count, left));
    raw.resize(size_t(count) * channels);
    size_t got = from_file > 0 ? std::fread(raw.data(), 2 * channels,
                                            size_t(from_file), file)
                               : 0;
    for (int c = 0; c < channels; ++c) {
      float *out = into[c].data();
      for (int i = 0; i < count; ++i) {
        out[i] = i < int(got) ? raw[size_t(i) * channels + c] / 32768.0f : 0;
      }
    }
    read += count;
  }
};

// Writes a 16-bit .wav and keeps what the loudness match needs.
struct WavOut {
  FILE *file = nullptr;
  int channels = 0;
  int64_t frames = 0;
  double sum_squares = 0;
  float peak = 0;
  std::vector<int16_t> raw;

  ~WavOut() {
    if (file) std::fclose(file);
  }

  bool Open(const char *path, int channel_count, int sample_rate) {
    channels = channel_count;
    file = OpenFile(path, "w+b");
    if (!file) return false;
    uint8_t head[44] = {};
    std::memcpy(head, "RIFF", 4);
    std::memcpy(head + 8, "WAVEfmt ", 8);
    PutLe32(head + 16, 16);
    PutLe16(head + 20, 1);
    PutLe16(head + 22, uint16_t(channels));
    PutLe32(head + 24, uint32_t(sample_rate));
    PutLe32(head + 28, uint32_t(sample_rate * channels * 2));
    PutLe16(head + 32, uint16_t(channels * 2));
    PutLe16(head + 34, 16);
    std::memcpy(head + 36, "data", 4);
    return std::fwrite(head, 1, 44, file) == 44;
  }

  bool Write(const std::vector<std::vector<float>> &from, int count) {
    raw.resize(size_t(count) * channels);
    for (int c = 0; c < channels; ++c) {
      const float *in = from[c].data();
      for (int i = 0; i < count; ++i) {
        // Measured as written: a peak past full scale is already cut here,
        // and counting it would turn the whole song down for nothing.
        float v = std::clamp(in[i], -1.0f, 1.0f);
        sum_squares += double(v) * v;
        peak = std::max(peak, std::fabs(v));
        raw[size_t(i) * channels + c] = int16_t(std::lround(v * 32767.0f));
      }
    }
    frames += count;
    return std::fwrite(raw.data(), 2 * channels, size_t(count), file) ==
           size_t(count);
  }

  // Multiplies everything written by [gain], in place.
  bool Scale(double gain) {
    std::vector<int16_t> block(size_t(kChunk) * channels);
    int64_t done = 0;
    while (done < frames) {
      int count = int(std::min<int64_t>(kChunk, frames - done));
      long at = long(44 + done * 2 * channels);
      std::fseek(file, at, SEEK_SET);
      if (std::fread(block.data(), 2 * channels, size_t(count), file) !=
          size_t(count)) {
        return false;
      }
      for (size_t i = 0; i < size_t(count) * channels; ++i) {
        block[i] = int16_t(std::clamp<long>(std::lround(block[i] * gain),
                                            -32768, 32767));
      }
      std::fseek(file, at, SEEK_SET);
      if (std::fwrite(block.data(), 2 * channels, size_t(count), file) !=
          size_t(count)) {
        return false;
      }
      done += count;
    }
    return true;
  }

  // Fills in the sizes the header left open.
  bool Finish() {
    uint8_t size[4];
    PutLe32(size, uint32_t(36 + frames * 2 * channels));
    std::fseek(file, 4, SEEK_SET);
    bool ok = std::fwrite(size, 1, 4, file) == 4;
    PutLe32(size, uint32_t(frames * 2 * channels));
    std::fseek(file, 40, SEEK_SET);
    ok = ok && std::fwrite(size, 1, 4, file) == 4;
    ok = std::fclose(file) == 0 && ok;
    file = nullptr;
    return ok;
  }
};

double SumSquares(const std::vector<std::vector<float>> &buffers, int count) {
  double sum = 0;
  for (auto &channel : buffers) {
    for (int i = 0; i < count; ++i) sum += double(channel[i]) * channel[i];
  }
  return sum;
}

}  // namespace

// Memory Dart can hand to the functions below (it has no malloc of its own
// without another package).
// The singer's usual pitch in Hz, measured in the .wav at [path] (a voice
// on its own, taken apart from the music), for the formant base: the
// median over the loud, clearly pitched parts. 0 when it can't tell.
static double MeasureVoice(const char *path) {
  WavIn in;
  if (in.Open(path) != 0) return 0;
  // Mono at about 11 kHz is plenty for a voice's pitch.
  const int step = std::max(1, in.sample_rate / 11025);
  const double rate = double(in.sample_rate) / step;
  std::vector<float> mono;
  mono.reserve(size_t(in.frames / step + 1));
  std::vector<std::vector<float>> block(in.channels,
                                        std::vector<float>(kChunk));
  float sum = 0;
  int summed = 0;
  for (int64_t done = 0; done < in.frames; done += kChunk) {
    const int count = int(std::min<int64_t>(kChunk, in.frames - done));
    in.Next(block, count);
    for (int i = 0; i < count; ++i) {
      for (int c = 0; c < in.channels; ++c) sum += block[c][i];
      if (++summed == step) {
        mono.push_back(sum / float(step * in.channels));
        sum = 0;
        summed = 0;
      }
    }
  }

  const int size = 1024, hop = 512;
  const int min_lag = int(rate / 400), max_lag = int(rate / 70);
  if (int(mono.size()) < size + max_lag) return 0;
  std::vector<std::pair<float, int64_t>> loudness;  // (rms, start)
  for (int64_t at = 0; at + size + max_lag <= int64_t(mono.size());
       at += hop) {
    double e = 0;
    for (int i = 0; i < size; ++i) e += mono[at + i] * mono[at + i];
    loudness.push_back({float(std::sqrt(e / size)), at});
  }
  // Only the louder half: quiet parts are breaths, echoes and what the
  // model left of the music.
  std::vector<float> levels;
  for (auto &l : loudness) levels.push_back(l.first);
  std::nth_element(levels.begin(), levels.begin() + levels.size() / 2,
                   levels.end());
  const float quiet = levels[levels.size() / 2];

  std::vector<double> pitches;
  std::vector<double> nsdf(max_lag + 1);
  for (auto &[level, at] : loudness) {
    if (level <= quiet || level < 0.003f) continue;
    const float *x = mono.data() + at;
    double best = 0;
    for (int lag = min_lag; lag <= max_lag; ++lag) {
      double r = 0, m = 0;
      for (int i = 0; i < size; ++i) {
        r += double(x[i]) * x[i + lag];
        m += double(x[i]) * x[i] + double(x[i + lag]) * x[i + lag];
      }
      nsdf[lag] = m > 0 ? 2 * r / m : 0;
      best = std::max(best, nsdf[lag]);
    }
    if (best < 0.6) continue;  // No clear pitch: a consonant, or noise.
    // The first peak close to the best: the pitch, not an octave below.
    for (int lag = min_lag + 1; lag < max_lag; ++lag) {
      if (nsdf[lag] >= 0.9 * best && nsdf[lag] >= nsdf[lag - 1] &&
          nsdf[lag] >= nsdf[lag + 1]) {
        pitches.push_back(rate / lag);
        break;
      }
    }
  }
  if (pitches.size() < 20) return 0;
  std::nth_element(pitches.begin(), pitches.begin() + pitches.size() / 2,
                   pitches.end());
  return std::clamp(pitches[pitches.size() / 2], 70.0, 400.0);
}

OB_EXPORT void *ob_alloc(int64_t bytes) {
  return std::calloc(size_t(bytes > 0 ? bytes : 1), 1);
}
OB_EXPORT void ob_free(void *memory) { std::free(memory); }

// Shifts the 16-bit .wav at [from] into a new 16-bit .wav at [to] (paths in
// UTF-8):
// - [semitones] moves the notes (12 = one octave up);
// - [formant_semitones] moves the voice's colour: up sounds thinner,
//   down heavier;
// - [keep_voice] non-zero keeps the voice's colour while the notes move,
//   so a shifted singer still sounds like themselves;
// - [voice_only] non-zero says [from] is the singer alone: their own pitch
//   is measured and used as the formant base, for a smoother colour.
// [control] is two int32s shared with the caller: [0] is written with the
// progress in thousandths, and a non-zero [1] asks it to stop.
//
// Returns 0 when done, 1 when stopped (the half-written [to] is left for
// the caller to delete), -1 when [from] can't be read, -2 when it isn't a
// 16-bit PCM .wav, and -3 when [to] can't be written.
OB_EXPORT int ob_shift_wav(const char *from, const char *to, double semitones,
                           double formant_semitones, int keep_voice,
                           int voice_only, int32_t *control) {
  volatile int32_t *progress = control;
  volatile int32_t *stop = control + 1;

  WavIn in;
  int opened = in.Open(from);
  if (opened != 0) return opened;
  WavOut out;
  if (!out.Open(to, in.channels, in.sample_rate)) return kCantWrite;

  const int channels = in.channels;
  const int64_t frames = in.frames;
  std::vector<std::vector<float>> input(channels), output(channels);

  signalsmith::stretch::SignalsmithStretch<float> stretch;
  stretch.presetDefault(channels, float(in.sample_rate));
  // The same settings as the samples tried by ear (8 kHz tonality limit,
  // 100 Hz formant base), with the singer's own pitch as the base when
  // they are on their own.
  double base = voice_only ? MeasureVoice(from) : 0;
  if (base <= 0) base = 100;
  stretch.setTransposeSemitones(float(semitones), 8000.0f / in.sample_rate);
  stretch.setFormantSemitones(float(formant_semitones), keep_voice != 0);
  stretch.setFormantBase(float(base / in.sample_rate));

  const int seek = stretch.outputSeekLength(1);
  const int interval = stretch.intervalSamples();
  double in_squares = 0;

  // Too short to shift (a fraction of a second). A copy as it is would
  // play without the pitch asked for: the player moves it instead.
  if (frames <= seek + interval) return kTooShort;

  // Lines the stretcher up so its first output is the song's first frame.
  for (auto &b : input) b.resize(std::max(seek, kChunk));
  for (auto &b : output) b.resize(std::max(interval, kChunk));
  in.Next(input, seek);
  in_squares += SumSquares(input, seek);
  stretch.outputSeek(input, seek);

  // At a rate of 1, each frame in gives a frame out. The last interval comes
  // from flush(), which ends without a click.
  const int64_t body = frames - interval;
  for (int64_t done = 0; done < body; done += kChunk) {
    if (*stop) return kCancelled;
    int count = int(std::min<int64_t>(kChunk, body - done));
    in.Next(input, count);
    // Only the song's own frames count towards its loudness.
    int64_t real = std::clamp<int64_t>(frames - (in.read - count), 0, count);
    in_squares += SumSquares(input, int(real));
    stretch.process(input, count, output, count);
    if (!out.Write(output, count)) return kCantWrite;
    *progress = int32_t(done * 950 / body);
  }
  stretch.flush(output, interval);
  if (!out.Write(output, interval)) return kCantWrite;

  // Back to the original's loudness, without pushing the peaks past full
  // scale, and within 6 dB either way.
  if (out.sum_squares > 0 && in_squares > 0) {
    double gain = std::sqrt(in_squares / out.sum_squares);
    if (out.peak > 0) gain = std::min(gain, 1.0 / out.peak);
    gain = std::clamp(gain, 0.5, 2.0);
    if (std::fabs(gain - 1) > 0.01 && !out.Scale(gain)) return kCantWrite;
  }
  *progress = 1000;
  return out.Finish() ? kDone : kCantWrite;
}
