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

// A power request, as `powercfg /requests` lists it. On a laptop with
// Modern Standby, SetThreadExecutionState alone isn't always enough once
// the screen goes off: "execution required" asks Windows not to freeze the
// app, so the music goes on.
HANDLE request = nullptr;
bool requested[3] = {false, false, false};

void Request(POWER_REQUEST_TYPE type, int slot, bool on) {
  if (requested[slot] == on) return;
  if (!request) {
    REASON_CONTEXT reason{POWER_REQUEST_CONTEXT_VERSION,
                          POWER_REQUEST_CONTEXT_SIMPLE_STRING};
    reason.Reason.SimpleReasonString =
        const_cast<LPWSTR>(L"Playing music");
    request = PowerCreateRequest(&reason);
    if (request == INVALID_HANDLE_VALUE) request = nullptr;
    if (!request) return;
  }
  const BOOL done =
      on ? PowerSetRequest(request, type) : PowerClearRequest(request, type);
  if (done) requested[slot] = on;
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
    const bool system = args && Flag(*args, "system");
    const bool display = args && Flag(*args, "display");
    EXECUTION_STATE state = ES_CONTINUOUS;
    if (system) state |= ES_SYSTEM_REQUIRED;
    if (display) state |= ES_DISPLAY_REQUIRED;
    SetThreadExecutionState(state);
    Request(PowerRequestSystemRequired, 0, system);
    Request(PowerRequestExecutionRequired, 1, system);
    Request(PowerRequestDisplayRequired, 2, display);
    result->Success();
  });
}
