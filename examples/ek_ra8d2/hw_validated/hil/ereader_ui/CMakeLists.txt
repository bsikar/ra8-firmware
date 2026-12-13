# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Per-app CMake stub for `ereader_ui`. All build logic lives in the shared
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
  project(ereader_ui LANGUAGES C ASM)
endif()

# Find the repo root from this app dir, depth-independent.
set(_d "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_d}/cmake/ra8_add_app.cmake" AND NOT "${_d}" STREQUAL "/")
  get_filename_component(_d "${_d}" DIRECTORY)
endwhile()
include("${_d}/cmake/ra8_add_app.cmake")

ra8_add_app(
  NAME ereader_ui
  STACK_BYTES 4400
  DESCRIPTION "E-reader device chrome (ra8_box + ra8_gfx) for RA8D2"
  LIBS ra8_app
       ra8_widget
       ra8_batt
       ra8_gfx
       ra8_ui
       ra8_keyboard
       ra8_box
       ra8_display_pal
       reflow
       zoom
       ra8_sdfont
       ra8_sdmmc_spi
       ra8_fs
       ra8_io_bus
)

# Bake the Latin-1 subset font (libs/ra8_fonts/literata_latin1.ttf) into .rodata so
# the Reading body reflows real text with no microSD card (see the per-font
# header libs/ra8_fonts/literata_latin1.zig). The hex array is generated at build time
# -- not committed -- so the ~37 KB of byte literals never reach the QC gates.
# ${_d} is the repo root resolved above.
# The font baker moved from Python to Zig (font_to_c, epic RA8FW-335); it is built for the
# HOST with the pinned toolchain even in this Arm cross build, and a missing zig
# is a configure-time error rather than a silently skipped bake.
set(_ra8_font_zig_target "thumb-freestanding-eabihf")
set(_ra8_font_zig_cpu "cortex_m85+fp_armv8d16sp")
if(COMMAND _ra8_zig_target_for_toolchain)
  _ra8_zig_target_for_toolchain(_ra8_font_zig_target _ra8_font_zig_cpu)
endif()
set(_ra8_baked_font_obj "${CMAKE_CURRENT_BINARY_DIR}/ra8_font_literata_latin1.o")
add_custom_command(
  OUTPUT "${_ra8_baked_font_obj}"
  COMMAND ${CMAKE_COMMAND} -E make_directory "${CMAKE_CURRENT_BINARY_DIR}/zig"
  COMMAND
    ${CMAKE_COMMAND} -E env ${RA8_ZIG_EXECUTABLE} build-obj
    -target ${_ra8_font_zig_target} -mcpu ${_ra8_font_zig_cpu}
    -O ${RA8_ZIG_OPTIMIZE} -ffunction-sections -fdata-sections -fno-unwind-tables -fno-compiler-rt
    "-Mroot=${_d}/libs/ra8_fonts/literata_latin1.zig"
    --cache-dir "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache"
    "-femit-bin=${_ra8_baked_font_obj}"
  DEPENDS "${_d}/libs/ra8_fonts/literata_latin1.zig" "${_d}/libs/ra8_fonts/literata_latin1.ttf"
  COMMENT "Embedding Latin-1 font via @embedFile (ereader_ui.elf)"
  VERBATIM
)
set_source_files_properties("${_ra8_baked_font_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
target_sources(ereader_ui.elf PRIVATE "${_ra8_baked_font_obj}")

# ---- Optional Settings app ("core uninstallable") -------------------------
# libs/ra8_app/inc/ra8_app.h documents RA8_APP_SETTINGS as the build-time knob
# that keeps an app out of the registry entirely: the Settings screen, its nav
# tap target and its registration are each guarded by `#ifdef RA8_APP_SETTINGS`
# in src/main.c, src/ereader_ui_input.c and src/ereader_ui_screens.c. Nothing
# declared the macro, so those blocks compiled in no configuration and the
# documented knob was unreachable. OFF by default so the shipped chrome (and
# `just apps::emulator::golden`) stays byte-identical; scripts/dev/ra8_apps.py
# carries the ON build as the `@app-settings` configuration.
option(RA8_APP_SETTINGS "Register the optional Settings app in the e-reader chrome" OFF)

if(TARGET ereader_ui.elf)
  target_compile_definitions(
    ereader_ui.elf PRIVATE $<$<BOOL:${RA8_APP_SETTINGS}>:RA8_APP_SETTINGS>
  )
endif()
