#include "media_controls.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Media.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.h>

#include <atomic>
#include <memory>
#include <string>

using flutter::EncodableMap;
using flutter::EncodableValue;
using winrt::Windows::Media::MediaPlaybackStatus;
using winrt::Windows::Media::MediaPlaybackType;
using winrt::Windows::Media::SystemMediaTransportControls;
using winrt::Windows::Media::SystemMediaTransportControlsButton;
using winrt::Windows::Storage::StorageFile;
using winrt::Windows::Storage::Streams::RandomAccessStreamReference;

namespace {

std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;
SystemMediaTransportControls controls{nullptr};
// Bumped on each update, so a cover that loads late for an earlier song
// isn't put on the current one.
std::atomic<int> generation{0};

std::string Text(const EncodableMap& args, const char* key) {
  const auto found = args.find(EncodableValue(key));
  if (found == args.end()) return {};
  const auto* text = std::get_if<std::string>(&found->second);
  return text ? *text : std::string();
}

void Update(const EncodableMap& args) {
  if (!controls) return;
  const auto title = Text(args, "title");
  if (title.empty()) {
    // Nothing playing: no empty panel.
    controls.IsEnabled(false);
    return;
  }
  controls.IsEnabled(true);
  const auto playing = args.find(EncodableValue("playing"));
  controls.PlaybackStatus(
      playing != args.end() && std::get<bool>(playing->second)
          ? MediaPlaybackStatus::Playing
          : MediaPlaybackStatus::Paused);

  auto updater = controls.DisplayUpdater();
  updater.Type(MediaPlaybackType::Music);
  auto music = updater.MusicProperties();
  music.Title(winrt::to_hstring(title));
  music.Artist(winrt::to_hstring(Text(args, "artist")));
  music.AlbumTitle(winrt::to_hstring(Text(args, "album")));
  updater.Thumbnail(nullptr);
  updater.Update();

  auto cover = Text(args, "cover");
  if (cover.empty()) return;
  for (auto& c : cover) {
    if (c == '/') c = '\\';
  }
  const int mine = ++generation;
  try {
    StorageFile::GetFileFromPathAsync(winrt::to_hstring(cover))
        .Completed([mine](const auto& operation, auto status) {
          if (status != winrt::Windows::Foundation::AsyncStatus::Completed ||
              mine != generation) {
            return;
          }
          try {
            auto updater = controls.DisplayUpdater();
            updater.Thumbnail(
                RandomAccessStreamReference::CreateFromFile(
                    operation.GetResults()));
            updater.Update();
          } catch (...) {
            // No cover in the panel; the song still shows.
          }
        });
  } catch (...) {
  }
}

}  // namespace

void RegisterMediaControls(flutter::BinaryMessenger* messenger, HWND window) {
  channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "offbeat/media",
      &flutter::StandardMethodCodec::GetInstance());
  try {
    auto interop = winrt::get_activation_factory<
        SystemMediaTransportControls, ISystemMediaTransportControlsInterop>();
    winrt::check_hresult(interop->GetForWindow(
        window, winrt::guid_of<SystemMediaTransportControls>(),
        winrt::put_abi(controls)));
    controls.IsPlayEnabled(true);
    controls.IsPauseEnabled(true);
    controls.IsNextEnabled(true);
    controls.IsPreviousEnabled(true);
    controls.IsEnabled(false);
    controls.ButtonPressed([window](const auto&, const auto& args) {
      PostMessage(window, kMediaButtonMessage,
                  static_cast<WPARAM>(args.Button()), 0);
    });
  } catch (...) {
    controls = nullptr;  // Older Windows: the in-app buttons still work.
  }

  channel->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() != "update") {
      result->NotImplemented();
      return;
    }
    try {
      if (const auto* args = std::get_if<EncodableMap>(call.arguments())) {
        Update(*args);
      }
      result->Success();
    } catch (const winrt::hresult_error& e) {
      result->Error("failed", winrt::to_string(e.message()));
    }
  });
}

bool HandleMediaControlsMessage(UINT message, WPARAM wparam) {
  if (message != kMediaButtonMessage) return false;
  const char* name = nullptr;
  switch (static_cast<SystemMediaTransportControlsButton>(wparam)) {
    case SystemMediaTransportControlsButton::Play:
      name = "play";
      break;
    case SystemMediaTransportControlsButton::Pause:
      name = "pause";
      break;
    case SystemMediaTransportControlsButton::Next:
      name = "next";
      break;
    case SystemMediaTransportControlsButton::Previous:
      name = "previous";
      break;
    default:
      return true;
  }
  if (channel) {
    channel->InvokeMethod("button", std::make_unique<EncodableValue>(name));
  }
  return true;
}
