#ifndef RUNNER_DECODE_H_
#define RUNNER_DECODE_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

// Posted to the window when a decode on its worker thread is done.
constexpr UINT kDecodeDoneMessage = WM_APP + 0x52;

// The "offbeat/decode" channel (also on Android: VocalCodec.kt):
// - toWav({from, to}) decodes a song with Media Foundation into a 16-bit,
//   44.1 kHz stereo .wav (for karaoke and natural vocals) and answers
//   {channels, sampleRate};
// - toM4a({from, to}) encodes a 16-bit .wav as AAC in an .m4a (natural
//   vocals).
// The work runs on a thread of its own, so the window keeps drawing; the
// answer goes out from the window's thread.
void RegisterDecodeChannel(flutter::BinaryMessenger* messenger, HWND window);

// Call from the window procedure; true if [message] was a finished decode.
bool HandleDecodeMessage(UINT message, WPARAM wparam);

#endif  // RUNNER_DECODE_H_
