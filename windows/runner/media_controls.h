#ifndef RUNNER_MEDIA_CONTROLS_H_
#define RUNNER_MEDIA_CONTROLS_H_

#include <flutter/binary_messenger.h>
#include <windows.h>

// Windows' media controls for OffBeat (lib/services/windows_media.dart):
// media keys while another window is in front, and the song with its cover
// in the panel by the volume. Buttons come in on another thread; they are
// posted to the window as this message and passed to Dart from there.
constexpr UINT kMediaButtonMessage = WM_APP + 0x51;

void RegisterMediaControls(flutter::BinaryMessenger* messenger, HWND window);

// Handles kMediaButtonMessage; false for any other message.
bool HandleMediaControlsMessage(UINT message, WPARAM wparam);

#endif  // RUNNER_MEDIA_CONTROLS_H_
