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
#include <winioctl.h>
#include <io.h>
#include <share.h>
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

struct LowPriorityScope {
#ifdef _WIN32
  int previous = ::GetThreadPriority(::GetCurrentThread());
  LowPriorityScope() {
    ::SetThreadPriority(::GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
  }
  ~LowPriorityScope() {
    if (previous != THREAD_PRIORITY_ERROR_RETURN) {
      ::SetThreadPriority(::GetCurrentThread(), previous);
    }
  }
#endif
};

FILE *OpenFile(const char *utf8_path, const char *mode) {
#ifdef _WIN32
  // Song and folder names can be in any script: open by UTF-16 path.
  auto wide = [](const char *text) {
    int n = MultiByteToWideChar(CP_UTF8, 0, text, -1, nullptr, 0);
    std::wstring out(n > 0 ? n : 1, L'\0');
    if (n > 0) MultiByteToWideChar(CP_UTF8, 0, text, -1, &out[0], n);
    return out;
  };
  // Shared: the player reads a song while it is still being written.
  return _wfsopen(wide(utf8_path).c_str(), wide(mode).c_str(), _SH_DENYNO);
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
  long data_at = 0;    // Where the samples start in the file.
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
        data_at = here;
        return 0;
      } else if (std::fseek(file, long(size + (size & 1)), SEEK_CUR)) {
        return kNotWav;
      }
    }
  }

  // Goes on from [frame].
  void SeekTo(int64_t frame) {
    read = frame;
    std::fseek(file, long(data_at + std::min(frame, frames) * 2 * channels),
               SEEK_SET);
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

// The singer's usual pitch in Hz, measured in the .wav at [path] (a voice
// on its own, taken apart from the music), for the formant base: the
// median over the loud, clearly pitched parts. 0 when it can't tell. With
// [music], the voice is what the song at [path] has more than that.
static double MeasureVoice(const char *path, const char *music = nullptr) {
  WavIn in, less;
  if (in.Open(path) != 0) return 0;
  if (music && (less.Open(music) != 0 || less.channels != in.channels)) {
    return 0;
  }
  // Mono at about 11 kHz is plenty for a voice's pitch.
  const int step = std::max(1, in.sample_rate / 11025);
  const double rate = double(in.sample_rate) / step;
  std::vector<float> mono;
  mono.reserve(size_t(in.frames / step + 1));
  std::vector<std::vector<float>> block(in.channels,
                                        std::vector<float>(kChunk));
  auto minus = block;
  float sum = 0;
  int summed = 0;
  for (int64_t done = 0; done < in.frames; done += kChunk) {
    const int count = int(std::min<int64_t>(kChunk, in.frames - done));
    in.Next(block, count);
    if (music) {
      less.Next(minus, count);
      for (int c = 0; c < in.channels; ++c) {
        for (int i = 0; i < count; ++i) block[c][i] -= minus[c][i];
      }
    }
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
  // A few hundred spread over the song tell as much as all of them.
  std::vector<int64_t> loud;
  for (auto &[level, at] : loudness) {
    if (level > quiet && level >= 0.003f) loud.push_back(at);
  }
  const size_t every = std::max<size_t>(1, loud.size() / 400);
  for (size_t l = 0; l < loud.size(); l += every) {
    const int64_t at = loud[l];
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

// Memory Dart can hand to the functions below (it has no malloc of its own
// without another package).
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
  LowPriorityScope low_priority;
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
  // they are on their own, and a slightly broader 150 Hz base on a full
  // mix so low drum/bass harmonics aren't tracked as vocal formants.
  double base = voice_only ? MeasureVoice(from) : 0;
  if (base <= 0) base = (!voice_only && keep_voice != 0) ? 150 : 100;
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

namespace {

// One part of a song (the whole of it, its singer or its music) on its way
// through the stretcher, from any point of the song on.
struct Lane {
  WavIn in, less;
  bool subtract = false;  // [in] less [less]: the singer.
  bool shifted = false;   // False: handed on as it is.
  signalsmith::stretch::SignalsmithStretch<float> stretch;
  std::vector<std::vector<float>> input, minus, output;
  // For the loudness match, which is made along the way.
  double in_squares = 0, out_squares = 0;
  float peak = 0, gain = 0;  // 0: not known yet.
  float bleed_gate = 1.0f;

  int Open(const char *from, const char *without) {
    int opened = in.Open(from);
    if (opened != 0 || !without) return opened;
    subtract = true;
    opened = less.Open(without);
    if (opened != 0) return opened;
    return less.channels == in.channels ? 0 : kNotWav;
  }

  void Shift(double semitones, double formant, bool keep_voice, double base) {
    shifted = true;
    stretch.presetDefault(in.channels, float(in.sample_rate));
    stretch.setTransposeSemitones(float(semitones), 8000.0f / in.sample_rate);
    stretch.setFormantSemitones(float(formant), keep_voice);
    stretch.setFormantBase(float(base / in.sample_rate));
  }

  void Read(int count) {
    in.Next(input, count);
    if (!subtract) return;
    less.Next(minus, count);
    for (int c = 0; c < in.channels; ++c) {
      for (int i = 0; i < count; ++i) {
        input[c][i] = std::clamp(input[c][i] - minus[c][i], -1.0f, 1.0f);
      }
    }
    // When the singer is silent, [in - less] holds only tiny residual music
    // bleed from the separator. Shifting that bleed with vocal formant
    // warping adds phasey hiss over the clean music lane, so attenuate pure
    // residual bleed smoothly when it sits >22 dB below the music.
    if (!shifted) return;
    constexpr int kSub = 64;
    for (int base_i = 0; base_i < count; base_i += kSub) {
      const int n = std::min(kSub, count - base_i);
      double v_energy = 0, m_energy = 0;
      for (int c = 0; c < in.channels; ++c) {
        for (int i = 0; i < n; ++i) {
          const float v = input[c][base_i + i];
          const float m = minus[c][base_i + i];
          v_energy += double(v) * v;
          m_energy += double(m) * m;
        }
      }
      const double denom = double(n * in.channels);
      const bool bleed_only = (v_energy / denom < 2.5e-5) &&
                              (v_energy < 0.0064 * m_energy);
      const float target = bleed_only ? 0.15f : 1.0f;
      const float rate = target > bleed_gate ? 0.25f : 0.05f;
      const float next_gate = bleed_gate + (target - bleed_gate) * rate;
      for (int c = 0; c < in.channels; ++c) {
        for (int i = 0; i < n; ++i) {
          const float g = bleed_gate + (next_gate - bleed_gate) * (i + 1) / n;
          input[c][base_i + i] *= g;
        }
      }
      bleed_gate = next_gate;
    }
  }

  void SeekTo(int64_t frame) {
    const int seek = shifted ? stretch.outputSeekLength(1) : 0;
    const size_t needed = size_t(std::max(seek, kChunk));
    for (auto *b : {&input, &minus, &output}) {
      if (b->size() != size_t(in.channels) ||
          (!b->empty() && (*b)[0].size() < needed)) {
        b->assign(in.channels, std::vector<float>(needed));
      }
    }
    bleed_gate = 1.0f;
    in.SeekTo(frame);
    if (subtract) less.SeekTo(frame);
    if (!shifted) return;
    stretch.reset();
    Read(seek);
    stretch.outputSeek(input, seek);
  }

  // The next [count] frames, before the loudness match.
  void Next(int count) {
    Read(count);
    if (!shifted) {
      std::swap(input, output);
      return;
    }
    const double chunk_in = SumSquares(input, count);
    stretch.process(input, count, output, count);
    const double chunk_out = SumSquares(output, count);
    // Only count blocks with real signal (not silent vocal intros holding
    // separation noise) towards loudness matching, so background noise is
    // never boosted by +6 dB before the singer enters.
    const double min_mean_sq = subtract ? 1e-4 : 1e-6;
    if (chunk_in >= double(count * in.channels) * min_mean_sq) {
      in_squares += chunk_in;
      out_squares += chunk_out;
    }
    for (auto &channel : output) {
      for (int i = 0; i < count; ++i) {
        peak = std::max(peak, std::fabs(channel[i]));
      }
    }
  }

  // The gain that brings what was made so far back to the original's
  // loudness, as in ob_shift_wav.
  float Wanted() const {
    if (!shifted || out_squares < 0.05 || in_squares < 0.05) return 1;
    double wanted = std::sqrt(in_squares / out_squares);
    if (peak > 0) wanted = std::min(wanted, 1.0 / std::min(peak, 1.0f));
    return float(std::clamp(wanted, 0.5, 2.0));
  }

  // Adds the frames made last to [mix], moving slowly to [Wanted].
  void AddTo(std::vector<std::vector<float>> &mix, int count) {
    if (gain == 0) gain = Wanted();
    const float to = gain + (Wanted() - gain) * 0.1f;
    for (int c = 0; c < in.channels; ++c) {
      for (int i = 0; i < count; ++i) {
        mix[c][i] += output[c][i] * (gain + (to - gain) * i / count);
      }
    }
    gain = to;
  }
};

// A .wav of a known length, filled in from anywhere while it is played.
struct WavLive {
  FILE *file = nullptr;
  int channels = 0;
  int unflushed = 0;
  std::vector<int16_t> raw, there;

  ~WavLive() {
    if (file) std::fclose(file);
  }

  bool Open(const char *path, int channel_count, int sample_rate,
            int64_t frames) {
    WavOut head;
    if (!head.Open(path, channel_count, sample_rate)) return false;
    head.frames = frames;
    if (!head.Finish()) return false;
    channels = channel_count;
    file = OpenFile(path, "r+b");
    if (!file) return false;
#ifdef _WIN32
    // Without this Windows first fills the skipped part with zeros.
    DWORD got = 0;
    DeviceIoControl(HANDLE(_get_osfhandle(_fileno(file))), FSCTL_SET_SPARSE,
                    nullptr, 0, nullptr, 0, &got, nullptr);
#endif
    // Its full length from the start: the player reads that when it opens.
    const int16_t zero = 0;
    std::fseek(file, long(44 + frames * 2 * channels - 2), SEEK_SET);
    return std::fwrite(&zero, 2, 1, file) == 1 && std::fflush(file) == 0;
  }

  // Writes [count] frames at [frame]; those from [fade_from] on (-1: none)
  // pass over into what is there already.
  bool Write(const std::vector<std::vector<float>> &from, int64_t frame,
             int count, int64_t fade_from = -1, int64_t fade_length = 1) {
    const long at = long(44 + frame * 2 * channels);
    raw.resize(size_t(count) * channels);
    const bool fades = fade_from >= 0 && frame + count > fade_from;
    if (fades) {
      there.assign(raw.size(), 0);
      std::fseek(file, at, SEEK_SET);
      if (std::fread(there.data(), 2 * channels, size_t(count), file) !=
          size_t(count)) {
        return false;
      }
    }
    for (int i = 0; i < count; ++i) {
      const float old =
          fades ? std::clamp(float(frame + i - fade_from) / fade_length, 0.0f,
                             1.0f)
                : 0;
      for (int c = 0; c < channels; ++c) {
        const size_t k = size_t(i) * channels + c;
        float v = std::clamp(from[c][i], -1.0f, 1.0f) * 32767.0f;
        if (old > 0) v += (there[k] - v) * old;
        raw[k] = int16_t(std::lround(v));
      }
    }
    std::fseek(file, at, SEEK_SET);
    if (std::fwrite(raw.data(), 2 * channels, size_t(count), file) !=
        size_t(count)) {
      return false;
    }
    // Flush roughly every ~0.75 s instead of every 93 ms chunk so disk I/O
    // doesn't contend with live playback and UI rendering.
    if (++unflushed >= 8) {
      unflushed = 0;
      return std::fflush(file) == 0;
    }
    return true;
  }

  bool Flush() {
    unflushed = 0;
    return !file || std::fflush(file) == 0;
  }
};

}  // namespace

// Like ob_shift_wav, but made to be played while it is made: [to] has its
// full length at once and is filled in from [start_ms] to the end, then from
// the beginning up to there. With [music] (the song without its singer, may
// be null) only the singer changes colour; the notes move in both.
//
// [control] is five int32s shared with the caller:
// [0] progress in thousandths; [1] non-zero asks it to stop;
// [2], [3] the part that can be played, from and to, in ms;
// [4] the singer's pitch in thousandths of Hz, for the next time this song
//     is made (0: not measured yet).
OB_EXPORT int ob_shift_live(const char *song, const char *music,
                            const char *to, double semitones,
                            double formant_semitones, int keep_voice,
                            int32_t start_ms, int32_t *control) {
  LowPriorityScope low_priority;
  volatile int32_t *shared = control;

  double base = (!music && keep_voice != 0) ? 150 : 100;
  if (music) {
    if (shared[4] <= 0) {
      const double found = MeasureVoice(song, music);
      shared[4] = int32_t((found > 0 ? found : 100) * 1000);
    }
    base = shared[4] / 1000.0;
  }

  Lane voice, band;
  int opened = voice.Open(song, music);
  if (opened == 0 && music) opened = band.Open(music, nullptr);
  if (opened != 0) return opened;
  const int channels = voice.in.channels;
  const int rate = voice.in.sample_rate;
  const int64_t frames = voice.in.frames;
  voice.Shift(semitones, formant_semitones, keep_voice != 0, base);
  if (music && semitones != 0) band.Shift(semitones, 0, false, 100);

  const int64_t start = std::max<int64_t>(int64_t(start_ms) * rate / 1000, 0);
  if (frames - start <
      voice.stretch.outputSeekLength(1) + voice.stretch.intervalSamples()) {
    return kTooShort;
  }
  WavLive out;
  if (!out.Open(to, channels, rate, frames)) return kCantWrite;

  std::vector<std::vector<float>> mix(channels, std::vector<float>(kChunk));
  auto ms = [&](int64_t frame) { return int32_t(frame * 1000 / rate); };
  int64_t made = 0;
  // Makes [from] to [until], fading into what is there from [fade_from] on.
  auto make = [&](int64_t from, int64_t until, int64_t fade_from) {
    voice.SeekTo(from);
    if (music) band.SeekTo(from);
    if (voice.gain == 0) {
      // About a second heard first, to start at the right loudness.
      for (int i = 0; i < 10; ++i) {
        voice.Next(kChunk);
        if (music) band.Next(kChunk);
      }
      voice.gain = voice.Wanted();
      band.gain = band.Wanted();
      voice.SeekTo(from);
      if (music) band.SeekTo(from);
    }
    for (int64_t at = from; at < until; at += kChunk) {
      if (shared[1]) return kCancelled;
      const int count = int(std::min<int64_t>(kChunk, until - at));
      for (auto &channel : mix) std::fill(channel.begin(), channel.end(), 0.f);
      voice.Next(count);
      voice.AddTo(mix, count);
      if (music) {
        band.Next(count);
        band.AddTo(mix, count);
      }
      if (!out.Write(mix, at, count, fade_from, rate / 10)) return kCantWrite;
      made += count;
      shared[0] = int32_t(std::min<int64_t>(made * 1000 / frames, 999));
      if (fade_from < 0) shared[3] = ms(at + count);
    }
    return out.Flush() ? kDone : kCantWrite;
  };

  shared[2] = shared[3] = ms(start);
  int result = make(start, frames, -1);
  if (result == kDone && start > 0) {
    // A little past where the first part began, whose very start is rough.
    const int64_t until = std::min<int64_t>(start + rate * 3 / 20, frames);
    result = make(0, until, std::max<int64_t>(until - rate / 10, 0));
  }
  if (result != kDone) return result;
  shared[2] = 0;
  shared[0] = 1000;
  return kDone;
}
