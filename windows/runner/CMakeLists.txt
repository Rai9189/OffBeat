cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "clipboard.cpp"
  "decode.cpp"
  "separate.cpp"
  "flutter_window.cpp"
  "japanese.cpp"
  "media_controls.cpp"
  "remux.cpp"
  "main.cpp"
  "power.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
# MeCab reads the kanji in Japanese lyrics (japanese.cpp); its dictionary
# is compiled along with it.
target_link_libraries(${BINARY_NAME} PRIVATE libmecab)
add_dependencies(${BINARY_NAME} mecab-ipadic)
# Windows Runtime APIs (C++/WinRT), e.g. the Japanese reading analyzer.
target_link_libraries(${BINARY_NAME} PRIVATE "WindowsApp.lib")
# Media Foundation, for fixing M4A files saved as .mp3 (remux.cpp) and
# decoding songs for karaoke (decode.cpp).
target_link_libraries(${BINARY_NAME} PRIVATE "mfplat.lib" "mfreadwrite.lib" "mfuuid.lib")
# Karaoke: kissfft for its spectrograms (separate.cpp); the model itself
# runs on Windows ML, part of Windows (WindowsApp.lib).
target_link_libraries(${BINARY_NAME} PRIVATE kissfft)
# C++/WinRT needs C++20 coroutines (C++17 falls back to removed ones).
target_compile_features(${BINARY_NAME} PRIVATE cxx_std_20)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
