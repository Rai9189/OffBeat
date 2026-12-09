#include "power.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>

#include <memory>

using flutter::EncodableMap;
using flutter::EncodableValue;

namespace {

std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;

bool Flag(const EncodableMap& args, const char* name) {
  const auto it = args.find(EncodableValue(name));
  if (it == args.end()) return false;
  const auto* value = std::get_if<bool>(&it->second);
  return value && *value;
}

}  // namespace

void RegisterPowerChannel(flutter::BinaryMessenger* messenger) {
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "offbeat/power",
      &flutter::StandardMethodCodec::GetInstance());
  channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "keepAwake") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<EncodableMap>(call.arguments());
    // ES_CONTINUOUS alone lets Windows sleep again. The state belongs to
    // this thread, the window's, which lives as long as the app.
    EXECUTION_STATE state = ES_CONTINUOUS;
    if (args && Flag(*args, "system")) state |= ES_SYSTEM_REQUIRED;
    if (args && Flag(*args, "display")) state |= ES_DISPLAY_REQUIRED;
    SetThreadExecutionState(state);
    result->Success();
  });
}
