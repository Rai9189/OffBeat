#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <string>

#include "flutter_window.h"
#include "separate.h"
#include "utils.h"

namespace {

// This program's own file, e.g. C:\...\OffBeat.exe.
std::wstring OwnPath() {
  wchar_t path[MAX_PATH];
  const DWORD length = ::GetModuleFileNameW(nullptr, path, MAX_PATH);
  return std::wstring(path, length);
}

struct Search {
  std::wstring path;
  HWND found = nullptr;
};

// Finds the OffBeat window of another process started from the same file.
BOOL CALLBACK FindOffBeat(HWND window, LPARAM param) {
  auto* search = reinterpret_cast<Search*>(param);
  wchar_t name[64];
  if (!::GetClassNameW(window, name, 64) ||
      wcscmp(name, L"FLUTTER_RUNNER_WIN32_WINDOW") != 0) {
    return TRUE;
  }
  DWORD pid = 0;
  ::GetWindowThreadProcessId(window, &pid);
  if (pid == ::GetCurrentProcessId()) return TRUE;
  HANDLE process =
      ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!process) return TRUE;
  wchar_t path[MAX_PATH];
  DWORD length = MAX_PATH;
  const bool same =
      ::QueryFullProcessImageNameW(process, 0, path, &length) &&
      _wcsicmp(path, search->path.c_str()) == 0;
  ::CloseHandle(process);
  if (!same) return TRUE;
  search->found = window;
  return FALSE;
}

// Brings the OffBeat that already runs to the front: restored if it was
// minimized, as if its taskbar button had been clicked.
// False when it has no window (yet, or any more).
bool ShowRunning(const std::wstring& path) {
  Search search{path};
  ::EnumWindows(FindOffBeat, reinterpret_cast<LPARAM>(&search));
  if (!search.found) return false;
  if (::IsIconic(search.found)) {
    ::ShowWindow(search.found, SW_RESTORE);
  } else {
    ::ShowWindow(search.found, SW_SHOW);
  }
  ::SetForegroundWindow(search.found);
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  if (command_line && wcsstr(command_line, L"--separate-worker") != nullptr) {
    return RunSeparateWorker();
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // One OffBeat at a time: starting it again (a shortcut, the Start menu)
  // shows the one that runs instead of opening a second player on the same
  // library. Keyed by the program's file, so a development build can still
  // run beside the installed one.
  std::wstring path = OwnPath();
  std::wstring name = L"OffBeat-";
  for (wchar_t c : path) name += c == L'\\' ? L'/' : towlower(c);
  // One without a window may be closing (just ended, or killed): wait up
  // to 5 s for it to go instead of quitting too.
  HANDLE single = nullptr;
  for (int tries = 0;; tries++) {
    single = ::CreateMutexW(nullptr, FALSE, name.c_str());
    if (!single || ::GetLastError() != ERROR_ALREADY_EXISTS) break;
    ::CloseHandle(single);
    if (ShowRunning(path) || tries == 25) return EXIT_SUCCESS;
    ::Sleep(200);
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  // Impeller holds ~500 MB of GPU memory on integrated graphics; Skia
  // looks the same here at about a third of the RAM.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"OffBeat", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
