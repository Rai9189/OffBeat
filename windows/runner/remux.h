#ifndef RUNNER_REMUX_H_
#define RUNNER_REMUX_H_

#include <flutter/binary_messenger.h>

// The "offbeat/remux" channel that Remux.kt answers on Android: copies the
// audio of an M4A saved as ".mp3" into a plain .m4a, sample for sample,
// here with Media Foundation. Nothing is decoded: the sound is the same.
void RegisterRemuxChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_REMUX_H_
