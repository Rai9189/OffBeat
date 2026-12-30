#ifndef RUNNER_SEPARATE_H_
#define RUNNER_SEPARATE_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

// Posted to the window by the separating thread: progress or the end.
constexpr UINT kSeparateMessage = WM_APP + 0x53;

// The "offbeat/separate" channel, for karaoke:
//
// - separate({model, from, to}) takes the singer out of [from] (a 16-bit,
//   44.1 kHz stereo .wav from decode.cpp) with the MDX-Net model at
//   [model], run on Windows ML (the graphics chip when it can), and writes
//   the music alone to [to], also as such a .wav. While it works, Dart is
//   called with progress({to, fraction}). One song at a time; more wait.
// - cancel() stops the song being separated, which then fails with
//   "cancelled".
// - release() frees the model's memory, for when karaoke is turned off.
void RegisterSeparateChannel(flutter::BinaryMessenger* messenger, HWND window);

// Call from the window procedure; true if [message] was the separator's.
bool HandleSeparateMessage(UINT message, WPARAM wparam, LPARAM lparam);

// Headless "--separate-worker" mode: runs Windows ML out of process so all
// DirectML/ONNX/GPU memory returns to the OS immediately on release/cancel.
int RunSeparateWorker();

#endif  // RUNNER_SEPARATE_H_
