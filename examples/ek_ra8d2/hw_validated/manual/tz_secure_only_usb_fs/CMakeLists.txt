# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Per-app CMake stub for `tz_secure_only_usb_fs`. All build logic lives in the shared
# cmake/ra8_add_app.cmake recipe; this file only names the app + its deps.
#
# Standalone:  cmake -S . -B build -DCMAKE_TOOLCHAIN_FILE=<repo>/cmake/toolchain-ra8d2.cmake
# Embedded:    pulled in by the top-level CMakeLists via add_subdirectory().
#
#
cmake_minimum_required(VERSION 3.20)

# A standalone `cmake -S . -B build` makes this file the top-level
# listfile, which CMake requires to contain a literal, direct project()
# call. The aggregate repo-root build instead pulls this app in via
# add_subdirectory() (project() is already called at the root), so guard on
# PARENT_DIRECTORY to avoid a redundant nested sub-project. ra8_add_app()
# below re-runs project() in the standalone case to apply the shared VERSION
# and the app description.
get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
if(NOT _ra8_has_parent)
  project(tz_secure_only_usb_fs LANGUAGES C ASM)
endif()

# Find the repo root from this app dir, depth-independent.
set(_d "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_d}/cmake/ra8_add_app.cmake" AND NOT "${_d}" STREQUAL "/")
  get_filename_component(_d "${_d}" DIRECTORY)
endwhile()
include("${_d}/cmake/ra8_add_app.cmake")

# Secure-world-only: no Non-Secure partition and no `-mcmse`, so the board
# map's NS_MRAM / NS_SRAM placeholders are simply unused regions here and
# its `.gnu.sgstubs` placement links empty. Neither costs this image
# anything, which leaves the ThreadX unused-memory sentinel as the only
# thing the old 299-line linker fork was actually carrying (RA8FW-309).
ra8_add_app(
  NAME tz_secure_only_usb_fs BOOT_PROFILE secure_only
  STACK_BYTES 2200
  DESCRIPTION "Secure-world-only USB CDC ACM echo experiment for RA8D2"
  USES rtos_tx_compat usbx THREADX_HEAP SDRAM
)
