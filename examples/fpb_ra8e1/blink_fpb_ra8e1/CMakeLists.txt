# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

cmake_minimum_required(VERSION 3.20)

project(
  blink_fpb_ra8e1
  LANGUAGES C ASM
  DESCRIPTION "FPB-RA8E1 freestanding LED blink and VCOM smoke firmware"
)

set(CMAKE_C_STANDARD 23)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS ON)

set(_ra8_root "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_ra8_root}/cmake/ra8_warnings.cmake" AND NOT "${_ra8_root}" STREQUAL "/")
  get_filename_component(_ra8_root "${_ra8_root}" DIRECTORY)
endwhile()
include("${_ra8_root}/cmake/ra8_warnings.cmake")

set(_ra8_board_dir "${_ra8_root}/libs/ra8_board_fpb_ra8e1")
set(_ra8_linker "${_ra8_board_dir}/ld/linker_script.ld")
set(_ra8_map "${CMAKE_CURRENT_BINARY_DIR}/blink_fpb_ra8e1.map")

add_executable(
  blink_fpb_ra8e1.elf
  "${_ra8_board_dir}/src/boot/startup.c"
  "${_ra8_board_dir}/src/ra8_board_fpb_ra8e1.c"
  "${CMAKE_CURRENT_SOURCE_DIR}/src/main.c"
)

target_include_directories(blink_fpb_ra8e1.elf PRIVATE "${_ra8_board_dir}/inc")
target_compile_options(blink_fpb_ra8e1.elf PRIVATE -ffreestanding -fno-builtin)
ra8_target_enable_project_warnings(blink_fpb_ra8e1.elf STACK_USAGE_BYTES 2048)

target_link_options(
  blink_fpb_ra8e1.elf
  PRIVATE
  -T${_ra8_linker}
  -Wl,-Map=${_ra8_map}
)
set_target_properties(blink_fpb_ra8e1.elf PROPERTIES LINK_DEPENDS "${_ra8_linker}")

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
