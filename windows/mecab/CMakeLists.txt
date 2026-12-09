# MeCab and its IPADIC dictionary, built from source, for reading the kanji
# in Japanese lyrics (runner/japanese.cpp). It is the same dictionary
# Kuromoji uses on Android, so the laptop reads lyrics as the phone does.
#
# The source is downloaded once at a fixed commit and checked against its
# hash. Builds libmecab.dll (next to offbeat.exe) and compiles the
# dictionary into data/mecab-ipadic.
include(FetchContent)
FetchContent_Declare(mecab_src
  URL "https://github.com/taku910/mecab/archive/61b90ba6e669dc2d7d533d4a80d206f3b31d52b1.zip"
  URL_HASH SHA256=cb654df442350c9913f29a00778aa162cdfcf39ed29c21ab4cdd2e20de0a2cba
)
FetchContent_MakeAvailable(mecab_src)
set(MECAB_SRC "${mecab_src_SOURCE_DIR}/mecab/src")
set(IPADIC_SRC "${mecab_src_SOURCE_DIR}/mecab-ipadic")

set(MECAB_DEFINITIONS
  _CRT_SECURE_NO_DEPRECATE MECAB_USE_THREAD HAVE_GETENV HAVE_WINDOWS_H
  HAVE_UNSIGNED_LONG_LONG_INT DIC_VERSION=102 VERSION="0.996"
  PACKAGE="mecab" MECAB_DEFAULT_RC="mecabrc"
)
set(MECAB_OPTIONS /EHsc /W0 "/FI${CMAKE_CURRENT_SOURCE_DIR}/mecab_msvc.h")

add_library(libmecab SHARED
  "${MECAB_SRC}/char_property.cpp" "${MECAB_SRC}/connector.cpp"
  "${MECAB_SRC}/context_id.cpp" "${MECAB_SRC}/dictionary.cpp"
  "${MECAB_SRC}/dictionary_compiler.cpp" "${MECAB_SRC}/dictionary_generator.cpp"
  "${MECAB_SRC}/dictionary_rewriter.cpp" "${MECAB_SRC}/eval.cpp"
  "${MECAB_SRC}/feature_index.cpp" "${MECAB_SRC}/iconv_utils.cpp"
  "${MECAB_SRC}/lbfgs.cpp" "${MECAB_SRC}/learner.cpp"
  "${MECAB_SRC}/learner_tagger.cpp" "${MECAB_SRC}/libmecab.cpp"
  "${MECAB_SRC}/nbest_generator.cpp" "${MECAB_SRC}/param.cpp"
  "${MECAB_SRC}/string_buffer.cpp" "${MECAB_SRC}/tagger.cpp"
  "${MECAB_SRC}/tokenizer.cpp" "${MECAB_SRC}/utils.cpp"
  "${MECAB_SRC}/viterbi.cpp" "${MECAB_SRC}/writer.cpp"
)
set_target_properties(libmecab PROPERTIES OUTPUT_NAME "libmecab")
target_compile_definitions(libmecab PRIVATE ${MECAB_DEFINITIONS} DLL_EXPORT)
target_compile_options(libmecab PRIVATE ${MECAB_OPTIONS})
target_link_libraries(libmecab PRIVATE advapi32)
# Users of the DLL include mecab.h from here.
target_include_directories(libmecab INTERFACE "${MECAB_SRC}")

# The tool that compiles the dictionary; only needed during the build.
add_executable(mecab-dict-index "${MECAB_SRC}/mecab-dict-index.cpp")
target_compile_definitions(mecab-dict-index PRIVATE ${MECAB_DEFINITIONS})
target_compile_options(mecab-dict-index PRIVATE ${MECAB_OPTIONS})
target_link_libraries(mecab-dict-index PRIVATE libmecab)

# IPADIC comes as EUC-JP text; compiled to UTF-8, as lyrics are. The DLL
# goes next to the tool first, so it can run.
set(IPADIC_OUT "${CMAKE_CURRENT_BINARY_DIR}/mecab-ipadic")
add_custom_command(
  OUTPUT "${IPADIC_OUT}/sys.dic"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${IPADIC_OUT}"
  COMMAND ${CMAKE_COMMAND} -E copy_if_different
    "$<TARGET_FILE:libmecab>" "$<TARGET_FILE_DIR:mecab-dict-index>"
  COMMAND mecab-dict-index -d "${IPADIC_SRC}" -o "${IPADIC_OUT}"
    -f EUC-JP -t UTF-8
  COMMAND ${CMAKE_COMMAND} -E copy "${IPADIC_SRC}/dicrc" "${IPADIC_OUT}/dicrc"
  COMMAND ${CMAKE_COMMAND} -E copy
    "${CMAKE_CURRENT_SOURCE_DIR}/mecabrc" "${IPADIC_OUT}/mecabrc"
  DEPENDS mecab-dict-index "${CMAKE_CURRENT_SOURCE_DIR}/mecabrc"
  COMMENT "Compiling the IPADIC dictionary for MeCab"
  VERBATIM
)
add_custom_target(mecab-ipadic DEPENDS "${IPADIC_OUT}/sys.dic")
set(MECAB_IPADIC_DIR "${IPADIC_OUT}" PARENT_SCOPE)
