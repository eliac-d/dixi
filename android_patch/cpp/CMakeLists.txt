cmake_minimum_required(VERSION 3.18)
project(orbit_llama CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

set(LLAMA_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../../llama.cpp)

add_subdirectory(${LLAMA_DIR} llama_build EXCLUDE_FROM_ALL)

add_library(orbit_llama SHARED orbit_llama_jni.cpp)

target_link_libraries(orbit_llama llama log)

target_include_directories(orbit_llama PRIVATE ${LLAMA_DIR}/include ${LLAMA_DIR}/ggml/include)

target_compile_options(orbit_llama PRIVATE -Wl,-z,max-page-size=16384)