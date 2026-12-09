#ifndef RUNNER_JAPANESE_H_
#define RUNNER_JAPANESE_H_

#include <flutter/binary_messenger.h>

// How Japanese lyrics are read on Windows, for romanized lyrics
// (lib/services/romanizer.dart): the "offbeat/japanese" channel that
// Japanese.kt answers on Android, here with MeCab and the same dictionary
// (Windows' own reading analyzer when MeCab can't load).
void RegisterJapaneseChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_JAPANESE_H_
