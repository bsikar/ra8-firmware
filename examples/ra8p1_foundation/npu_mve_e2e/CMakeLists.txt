# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Per-app CMake build file for `npu_mve_e2e` -- RA8P1 end-to-end Cortex-M85
# Helium/MVE preprocessing + real Ethos-U55 Vela Conv2D inference + MVE
# dot-product post-processing verification.
#
# Build standalone with the RA8P1 toolchain (excluded from the top-level RA8D2
# unified build via the "ra8p1_foundation" skip in the root CMakeLists.txt):
#
#   cmake -S . -B build -DCMAKE_TOOLCHAIN_FILE=<repo>/cmake/toolchain-ra8p1.cmake
#   cmake --build build
#
# or via `just apps::build npu_mve_e2e`.

cmake_minimum_required(VERSION 3.20)

get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
if(NOT _ra8_has_parent)
  project(npu_mve_e2e LANGUAGES C ASM)
endif()

# Find the repo root from this app dir, depth-independent.
set(_d "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_d}/cmake/ra8_add_app.cmake" AND NOT "${_d}" STREQUAL "/")
  get_filename_component(_d "${_d}" DIRECTORY)
endwhile()
include("${_d}/cmake/ra8_add_app.cmake")

ra8_add_app(
  NAME npu_mve_e2e
  BOARD ra8p1
  STACK_BYTES 2400
  DESCRIPTION "RA8P1 end-to-end MVE/Helium + Ethos-U55 Vela Conv2D inference (R7KA8P1KFLCAC)"
)

target_include_directories(npu_mve_e2e.elf PRIVATE "${_d}/tools/vela/generated")
