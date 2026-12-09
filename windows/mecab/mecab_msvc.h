// Fixes for building MeCab 0.996 (taku910/mecab) with today's MSVC,
// without touching its source: forced in front of every file (/FI).

// common.h defines WPATH_FORCE only for MinGW; MSVC needs it too.
#define WPATH_FORCE(path) (MeCab::Utf8ToWide(path).c_str())

// dictionary.cpp uses std::binary_function without including <functional>.
#include <functional>
