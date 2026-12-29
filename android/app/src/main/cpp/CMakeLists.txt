cmake_minimum_required(VERSION 3.22.1)
project(vyromp3 C)

set(CMAKE_C_STANDARD 99)
set(CMAKE_C_EXTENSIONS ON)

# The encoder is heavy number crunching: keep it optimised in debug builds too.
set(CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG} -O2")

file(GLOB LAME_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/lame/libmp3lame/*.c)

# LAME stays a separate library (LGPL).
add_library(mp3lame SHARED ${LAME_SOURCES})
target_compile_definitions(mp3lame PRIVATE HAVE_CONFIG_H)
target_include_directories(mp3lame
    PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} lame/libmp3lame
    PUBLIC lame/include)
target_compile_options(mp3lame PRIVATE -w)
target_link_libraries(mp3lame PRIVATE m)

add_library(vyromp3 SHARED vyro_mp3_jni.c)
target_link_libraries(vyromp3 PRIVATE mp3lame)

# Android 15 devices may use 16 KB memory pages.
target_link_options(mp3lame PRIVATE -Wl,-z,max-page-size=16384)
target_link_options(vyromp3 PRIVATE -Wl,-z,max-page-size=16384)
