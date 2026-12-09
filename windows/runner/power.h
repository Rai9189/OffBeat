#ifndef RUNNER_POWER_H_
#define RUNNER_POWER_H_

#include <flutter/binary_messenger.h>

// The "offbeat/power" channel (lib/services/power.dart): keeps the laptop
// from sleeping while music plays or a download runs, and the screen on
// while Now Playing is open.
void RegisterPowerChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_POWER_H_
