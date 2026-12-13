# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

cmake_minimum_required(VERSION 3.20)

project(
  blink_fpb_ra8e1
  LANGUAGES C ASM
  DESCRIPTION "FPB-RA8E1 freestanding LED blink and VCOM smoke firmware"
)

set(_ra8_root "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_ra8_root}/cmake/ra8_warnings.cmake" AND NOT "${_ra8_root}" STREQUAL "/")
  get_filename_component(_ra8_root "${_ra8_root}" DIRECTORY)
endwhile()
include("${_ra8_root}/cmake/ra8_warnings.cmake")

find_program(RA8_ZIG_EXECUTABLE zig REQUIRED)

set(_ra8_board_dir "${_ra8_root}/libs/ra8_board_fpb_ra8e1")
set(_ra8_linker "${_ra8_board_dir}/ld/linker_script.ld")
set(_ra8_map "${CMAKE_CURRENT_BINARY_DIR}/blink_fpb_ra8e1.map")
set(_ra8_zig_dir "${CMAKE_CURRENT_BINARY_DIR}/zig")
file(MAKE_DIRECTORY "${_ra8_zig_dir}")

set(_ra8_zig_target "thumb-freestanding-eabihf")
if("$ENV{RA8_ZIG_EIL_M33}" STREQUAL "1")
  set(_ra8_zig_cpu "cortex_m33+fp_armv8d16sp")
else()
  set(_ra8_zig_cpu "cortex_m85+fp_armv8d16sp")
endif()

function(_fpb_zig_obj _src _name _out)
  set(_obj "${_ra8_zig_dir}/${_name}.o")
  add_custom_command(
    OUTPUT "${_obj}"
    COMMAND
      "${RA8_ZIG_EXECUTABLE}" build-obj -fno-unwind-tables -O ReleaseSmall -target
      ${_ra8_zig_target} -mcpu ${_ra8_zig_cpu} -femit-bin=${_obj} "${_src}"
    DEPENDS "${_src}"
    COMMENT "Compiling Zig object ${_name}.o (${_ra8_zig_cpu})"
    VERBATIM
  )
  set(${_out} "${_obj}" PARENT_SCOPE)
endfunction()

_fpb_zig_obj("${_ra8_board_dir}/src/boot/startup.zig" "startup" _obj_startup)
_fpb_zig_obj("${_ra8_board_dir}/src/ra8_board_fpb_ra8e1.zig" "ra8_board_fpb_ra8e1" _obj_board)
_fpb_zig_obj("${CMAKE_CURRENT_SOURCE_DIR}/src/main.zig" "main" _obj_main)

set(_zig_objs "${_obj_startup}" "${_obj_board}" "${_obj_main}")
set_source_files_properties(${_zig_objs} PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

add_executable(blink_fpb_ra8e1.elf ${_zig_objs})
set_target_properties(
  blink_fpb_ra8e1.elf PROPERTIES LINKER_LANGUAGE C LINK_DEPENDS "${_ra8_linker}"
)
target_link_options(
  blink_fpb_ra8e1.elf
  PRIVATE
  -T${_ra8_linker}
  -Wl,-Map=${_ra8_map}
)

find_package(Python3 REQUIRED COMPONENTS Interpreter)

add_custom_command(
  TARGET blink_fpb_ra8e1.elf
  POST_BUILD
  COMMAND ${CMAKE_OBJCOPY} -O ihex $<TARGET_FILE:blink_fpb_ra8e1.elf> blink_fpb_ra8e1.hex
  COMMAND ${CMAKE_OBJCOPY} -O binary $<TARGET_FILE:blink_fpb_ra8e1.elf> blink_fpb_ra8e1.bin
  COMMAND ${CMAKE_SIZE} $<TARGET_FILE:blink_fpb_ra8e1.elf>
  COMMAND
    ${Python3_EXECUTABLE} "${_ra8_root}/scripts/checks/check_freestanding_runtime.py"
    --check-scripts --elf $<TARGET_FILE:blink_fpb_ra8e1.elf> --map "${_ra8_map}"
    --app-name blink_fpb_ra8e1
  COMMENT "Generating blink_fpb_ra8e1.hex / .bin and running freestanding runtime gate"
)
