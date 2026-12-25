cmake_minimum_required(VERSION 3.18)
project(orbit_whisper CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)

set(WHISPER_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../../whisper.cpp)

add_subdirectory(${WHISPER_DIR} whisper_build EXCLUDE_FROM_ALL)

add_library(orbit_whisper SHARED orbit_whisper_jni.cpp)

target_compile_options(orbit_whisper PRIVATE -fvisibility=hidden)
target_link_libraries(orbit_whisper whisper log)
target_include_directories(orbit_whisper PRIVATE ${WHISPER_DIR}/include ${WHISPER_DIR}/ggml/include)
target_link_options(orbit_whisper PRIVATE -Wl,-z,max-page-size=16384 -Wl,--exclude-libs,ALL)
