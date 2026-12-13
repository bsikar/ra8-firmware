# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Per-app CMake stub for `cpu1_pingpong`. The Cortex-M85 (CPU0) image is
# built by the shared cmake/ra8_add_app.cmake recipe; the Cortex-M33 (CPU1)
# image is a second executable that is objcopy'd into the M85 ELF so one
# SWD flash drops both cores' images.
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
  project(cpu1_pingpong LANGUAGES C ASM)
endif()

# Find the repo root from this app dir, depth-independent.
set(_d "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_d}/cmake/ra8_add_app.cmake" AND NOT "${_d}" STREQUAL "/")
  get_filename_component(_d "${_d}" DIRECTORY)
endwhile()
include("${_d}/cmake/ra8_add_app.cmake")

ra8_add_app(
  NAME cpu1_pingpong CPU1_IMAGE
  STACK_BYTES 2200 AUX_SRCS src/cpu1_main.zig
  DESCRIPTION "Bare-metal cpu1_pingpong firmware for RA8D2"
)

#############################################################################
# Second (Cortex-M33 / CPU1) image, embedded into the M85 ELF
#############################################################################
if(CMAKE_C_COMPILER_ID STREQUAL "GNU" AND CMAKE_SYSTEM_NAME STREQUAL "Generic")
  # The shared M33 map (RA8FW-309) -- this app's copy was byte-identical to it.
  set(CPU1_LINKER_SCRIPT ${RA8_REPO_ROOT}/libs/ra8_board_ek_ra8d2/ld/linker_script_cpu1.ld)
  set(CPU1_NAME cpu1_pingpong_cpu1)
  if(NOT RA8_ZIG_EXECUTABLE)
    find_program(RA8_ZIG_EXECUTABLE zig)
  endif()
  if(NOT RA8_ZIG_EXECUTABLE)
    message(FATAL_ERROR "ra8: cpu1_pingpong requires zig to compile src/cpu1_main.zig")
  endif()

  set(CPU1_MAIN_OBJ ${CMAKE_CURRENT_BINARY_DIR}/zig/cpu1_main.zig.o)
  add_custom_command(
    OUTPUT ${CPU1_MAIN_OBJ}
    COMMAND ${CMAKE_COMMAND} -E make_directory ${CMAKE_CURRENT_BINARY_DIR}/zig
    COMMAND
      ${CMAKE_COMMAND} -E env ${RA8_ZIG_EXECUTABLE} build-obj -target thumb-freestanding-eabihf
      -mcpu cortex_m33+fp_armv8d16sp -O ${RA8_ZIG_OPTIMIZE} -fno-unwind-tables -fno-compiler-rt
      ${CMAKE_CURRENT_SOURCE_DIR}/src/cpu1_main.zig --cache-dir
      ${CMAKE_CURRENT_BINARY_DIR}/zig/.cache -femit-bin=${CPU1_MAIN_OBJ}
    DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/src/cpu1_main.zig
    COMMENT
      "Building Zig CPU1 unit cpu1_main for thumb-freestanding-eabihf cortex_m33+fp_armv8d16sp"
    VERBATIM
  )
  set_source_files_properties(${CPU1_MAIN_OBJ} PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

  add_executable(${CPU1_NAME}.elf ${CPU1_MAIN_OBJ})
  set_target_properties(${CPU1_NAME}.elf PROPERTIES LINKER_LANGUAGE C)
  target_compile_definitions(${CPU1_NAME}.elf PRIVATE RA8_BUILD_FOR_CPU1)
  # ra8_log is Zig now and ra8_scb followed with the fault block,
  # so this image cannot pick either up by compiling
  # libs/ra8_core/src/*.c by path: it links ra8_core's archive instead,
  # cross-built for THIS image's core rather than the parent app's. A
  # freestanding build of ra8_core composes its two roots into one archive,
  # so this one call brings the log backend, ra8_err_to_str and the
  # freestanding primitives together.
  ra8_link_zig_library_for_cpu(
    TARGET
    ${CPU1_NAME}.elf
    LIB
    ra8_core
    CPU
    cortex_m33
    FLOAT
    hard
  )
  ra8_link_zig_library_for_cpu(
    TARGET
    ${CPU1_NAME}.elf
    LIB
    ra8_hal
    CPU
    cortex_m33
    FLOAT
    hard
  )
  target_compile_options(
    ${CPU1_NAME}.elf
    PRIVATE -mcpu=cortex-m33
            -mthumb
            -mfloat-abi=hard
            -mfpu=fpv5-sp-d16
            -ffreestanding
            -fno-builtin
            -fshort-enums
            -Os
            -g3
  )
  target_link_options(
    ${CPU1_NAME}.elf
    PRIVATE
    -mcpu=cortex-m33
    -mthumb
    -mfloat-abi=hard
    -mfpu=fpv5-sp-d16
    -nostartfiles
    -T${CPU1_LINKER_SCRIPT}
    -Wl,--Map=${CPU1_NAME}.map
  )
  # This app hand-rolls its CPU1 target instead of calling
  # ra8_add_cpu1_image(), so it repeats that helper's narrow include path --
  # now including the board directory, which carries the dual-core memory map
  # (ra8_board_ek_ra8d2_dualcore.h) that shared_pingpong.h names. Only
  # freestanding-clean headers may be reached from a Cortex-M33 TU.
  target_include_directories(
    ${CPU1_NAME}.elf
    PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/inc
            ${CMAKE_CURRENT_SOURCE_DIR}/src
            ${RA8_REPO_ROOT}/arch/armv8m/inc
            ${RA8_REPO_ROOT}/libs/ra8_core/inc
            ${RA8_REPO_ROOT}/soc/ra8/inc
            ${RA8_REPO_ROOT}/libs/ra8_hal/inc
            ${_ra8_board_dir}/inc
  )
  set_target_properties(
    ${CPU1_NAME}.elf PROPERTIES LINKER_LANGUAGE C LINK_DEPENDS ${CPU1_LINKER_SCRIPT}
  )
  add_custom_command(
    TARGET ${CPU1_NAME}.elf
    POST_BUILD
    COMMAND ${CMAKE_OBJCOPY} -O ihex $<TARGET_FILE:${CPU1_NAME}.elf> ${CPU1_NAME}.hex
    COMMAND ${CMAKE_OBJCOPY} -O binary $<TARGET_FILE:${CPU1_NAME}.elf> ${CPU1_NAME}.bin
    COMMAND ${CMAKE_SIZE} $<TARGET_FILE:${CPU1_NAME}.elf>
    COMMENT "Emitting ${CPU1_NAME}.hex / .bin and reporting its size"
  )

  # Pack the CPU1 .bin as a relocatable .cpu1_image object and link it into
  # the M85 ELF; linker_script.ld pins .cpu1_image at ORIGIN(MRAM_CPU1) so
  # one .hex covers MRAM (0x02000000) and MRAM_CPU1 (0x020C0000).
  set(CPU1_BIN ${CMAKE_CURRENT_BINARY_DIR}/${CPU1_NAME}.bin)
  set(CPU1_BLOB_OBJ ${CMAKE_CURRENT_BINARY_DIR}/${CPU1_NAME}_blob.o)
  add_custom_command(
    OUTPUT ${CPU1_BLOB_OBJ}
    COMMAND ${CMAKE_OBJCOPY} -I binary -O elf32-littlearm -B arm --rename-section
            .data=.cpu1_image,alloc,load,readonly,contents ${CPU1_BIN} ${CPU1_BLOB_OBJ}
    DEPENDS ${CPU1_NAME}.elf
    WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}
    COMMENT "Packing ${CPU1_NAME}.bin as relocatable .cpu1_image object"
  )
  target_sources(cpu1_pingpong.elf PRIVATE ${CPU1_BLOB_OBJ})
  set_source_files_properties(${CPU1_BLOB_OBJ} PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
  add_dependencies(cpu1_pingpong.elf ${CPU1_NAME}.elf)
endif()
