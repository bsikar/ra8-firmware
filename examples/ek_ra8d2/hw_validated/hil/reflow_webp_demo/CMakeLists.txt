# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

cmake_minimum_required(VERSION 3.20)

get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
if(NOT _ra8_has_parent)
  project(reflow_webp_demo LANGUAGES C ASM)
endif()

set(_d "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_d}/cmake/ra8_add_app.cmake" AND NOT "${_d}" STREQUAL "/")
  get_filename_component(_d "${_d}" DIRECTORY)
endwhile()
include("${_d}/cmake/ra8_add_app.cmake")

ra8_add_app(
  NAME reflow_webp_demo
  STACK_BYTES 8192
  DESCRIPTION "Demonstrate inline WebP decoding in reflow text layout"
  LIBS ra8_gfx
       ra8_display_pal
       reflow
       webp
)

# The font baker moved from Python to Zig (font_to_c); it is built for the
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
  COMMENT "Embedding Latin-1 font via @embedFile (reflow_webp_demo.elf)"
  VERBATIM
)
set_source_files_properties("${_ra8_baked_font_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
target_sources(reflow_webp_demo.elf PRIVATE "${_ra8_baked_font_obj}")
