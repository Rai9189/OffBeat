# Natural vocals (offbeat_stretch.cpp): one shared library for Android
# (android/app/build.gradle.kts) and Windows (windows/CMakeLists.txt),
# loaded from Dart through dart:ffi.
#
# Signalsmith Stretch and the Signalsmith linear library it uses (both MIT)
# are downloaded once at fixed commits and checked against their hashes, as
# MeCab and kissfft are. Both are header-only.
cmake_minimum_required(VERSION 3.14)
project(offbeat_stretch LANGUAGES CXX)

include(FetchContent)
FetchContent_Declare(signalsmith_stretch
  URL "https://github.com/Signalsmith-Audio/signalsmith-stretch/archive/88061fd4eda56a2353c5d65c74aa3f4ccf76f9da.zip"
  URL_HASH SHA256=717711bcf859a9a9a8cbb4baa6a8f994ca594368335eb73430fb6ac98ff1fc04
  # Only the headers are wanted, not the project's own CMake files.
  SOURCE_SUBDIR "no-cmake-project"
  DOWNLOAD_EXTRACT_TIMESTAMP TRUE
)
# linear 0.6.6, the version this Stretch commit was made with.
FetchContent_Declare(signalsmith_linear
  URL "https://github.com/Signalsmith-Audio/linear/archive/7bb1c8f36794d6980080ce817c91f8da8fe56a66.zip"
  URL_HASH SHA256=f9a7b159488c6e2940718d6de1048996cecdb7fadac9c142b677953f52df15d4
  SOURCE_SUBDIR "no-cmake-project"
  DOWNLOAD_EXTRACT_TIMESTAMP TRUE
)
FetchContent_MakeAvailable(signalsmith_stretch signalsmith_linear)

add_library(offbeat_stretch SHARED offbeat_stretch.cpp)
set_target_properties(offbeat_stretch PROPERTIES
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON
  CXX_VISIBILITY_PRESET hidden
)
# SYSTEM: their own warnings (float conversions) aren't ours to fix.
target_include_directories(offbeat_stretch SYSTEM PRIVATE
  "${signalsmith_stretch_SOURCE_DIR}"
  "${signalsmith_linear_SOURCE_DIR}/include"
)
if(MSVC)
  # Built as for release even in the app's debug builds (this folder
  # only): with the debug runtime and settings, shifting a song takes about
  # 8x as long. Safe, as no C++ library types cross the library's edge.
  set(CMAKE_CXX_FLAGS_DEBUG "${CMAKE_CXX_FLAGS_RELEASE}")
  target_compile_options(offbeat_stretch PRIVATE /O2 /EHsc /W3)
  target_compile_definitions(offbeat_stretch PRIVATE NOMINMAX _CRT_SECURE_NO_WARNINGS)
else()
  target_compile_options(offbeat_stretch PRIVATE -O2)
endif()
if(ANDROID)
  # Android 15+ devices may use 16 KB memory pages.
  target_link_options(offbeat_stretch PRIVATE "-Wl,-z,max-page-size=16384")
endif()
