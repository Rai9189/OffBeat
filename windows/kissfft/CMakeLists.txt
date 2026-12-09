# kissfft (BSD-3-Clause), built from source, for the spectrograms the
# karaoke model reads and writes (runner/separate.cpp). Its real FFT takes
# the model's 6144-point frames (2^11 x 3), which a power-of-two FFT can't.
#
# The source is downloaded once at a fixed release and checked against its
# hash, as MeCab is.
include(FetchContent)
FetchContent_Declare(kissfft_src
  URL "https://github.com/mborgerding/kissfft/archive/refs/tags/131.1.0.zip"
  URL_HASH SHA256=9c2e19cc34ed910dcb509fd8ab561a523b923b6578703ace8c8f37f5a286bb25
  # Only the sources are wanted, not kissfft's own CMake project: this
  # folder has none, so nothing of it is added.
  SOURCE_SUBDIR "no-cmake-project"
)
FetchContent_MakeAvailable(kissfft_src)

add_library(kissfft STATIC
  "${kissfft_src_SOURCE_DIR}/kiss_fft.c"
  "${kissfft_src_SOURCE_DIR}/kiss_fftr.c"
)
target_compile_definitions(kissfft PUBLIC kiss_fft_scalar=float)
target_compile_options(kissfft PRIVATE /W0)
target_include_directories(kissfft PUBLIC "${kissfft_src_SOURCE_DIR}")
