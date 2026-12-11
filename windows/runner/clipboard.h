#ifndef RUNNER_CLIPBOARD_H_
#define RUNNER_CLIPBOARD_H_

#include <flutter/binary_messenger.h>

// The "offbeat/clipboard" channel (lib/services/pasted_picture.dart): what
// a browser's "Copy image" left on the clipboard, for pasting a cover.
void RegisterClipboardChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_CLIPBOARD_H_
