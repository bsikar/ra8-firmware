# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# port/nimble/CMakeLists.txt
#
# Defines the `nimble_port_threadx` interface library and compiles the
# Zig-implemented NimBLE/ThreadX port static archive for target builds.

cmake_minimum_required(VERSION 3.20)

add_library(nimble_port_threadx INTERFACE)

target_include_directories(nimble_port_threadx INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/inc)

find_program(RA8_NIMBLE_ZIG_EXECUTABLE zig)
if(RA8_NIMBLE_ZIG_EXECUTABLE AND CMAKE_SYSTEM_NAME STREQUAL "Generic")
  get_filename_component(_ra8_nimble_repo_root "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
  ra8_zig_package_dir(threadx _ra8_nimble_threadx_dir)
  ra8_zig_package_dir(nimble _ra8_nimble_vendor_dir)

  execute_process(
    COMMAND "${CMAKE_C_COMPILER}" -print-file-name=include
    OUTPUT_VARIABLE _ra8_nimble_gcc_inc
    OUTPUT_STRIP_TRAILING_WHITESPACE
  )
  execute_process(
    COMMAND "${CMAKE_C_COMPILER}" -print-sysroot
    OUTPUT_VARIABLE _ra8_nimble_sysroot
    OUTPUT_STRIP_TRAILING_WHITESPACE
  )
  set(_ra8_nimble_libc_inc "${_ra8_nimble_sysroot}/include")

  set(_ra8_nimble_zig_prefix "${CMAKE_CURRENT_BINARY_DIR}/zig_port")
  set(_ra8_nimble_port_archive "${_ra8_nimble_zig_prefix}/lib/libra8_nimble_port.a")

  file(
    GLOB_RECURSE
    _ra8_nimble_zig_srcs
    CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/src/*.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/build.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/build.zig.zon"
  )

  set(_ra8_nimble_zig_opt "${RA8_ZIG_OPTIMIZE}")
  if(NOT _ra8_nimble_zig_opt)
    set(_ra8_nimble_zig_opt "ReleaseSmall")
  endif()

  add_custom_command(
    OUTPUT "${_ra8_nimble_port_archive}"
    COMMAND
      "${CMAKE_COMMAND}" -E env "${RA8_NIMBLE_ZIG_EXECUTABLE}" build --build-file
      "${CMAKE_CURRENT_SOURCE_DIR}/build.zig" --prefix "${_ra8_nimble_zig_prefix}" --cache-dir
      "${_ra8_nimble_zig_prefix}/.zig-cache" -Dtarget=thumb-freestanding-eabihf
      -Dcpu=cortex_m85+fp_armv8d16sp -Doptimize=${_ra8_nimble_zig_opt} -Dwith-port-archive=true
      -Dnimble-root=${_ra8_nimble_vendor_dir} -Dthreadx-root=${_ra8_nimble_threadx_dir}
      -Dra8-root=${_ra8_nimble_repo_root} -Dgcc-include=${_ra8_nimble_gcc_inc}
      -Dlibc-include=${_ra8_nimble_libc_inc}
    DEPENDS ${_ra8_nimble_zig_srcs}
    COMMENT "Building Zig NimBLE/ThreadX port archive"
    VERBATIM
  )
  add_custom_target(nimble_port_zig_archive ALL DEPENDS "${_ra8_nimble_port_archive}")
  add_library(ra8_nimble_port_zig STATIC IMPORTED GLOBAL)
  set_target_properties(
    ra8_nimble_port_zig PROPERTIES IMPORTED_LOCATION "${_ra8_nimble_port_archive}"
  )
  add_dependencies(ra8_nimble_port_zig nimble_port_zig_archive)

  target_link_libraries(
    nimble_port_threadx
    INTERFACE -Wl,--whole-archive
              $<TARGET_FILE:ra8_nimble_port_zig>
              -Wl,--no-whole-archive
              $<TARGET_FILE:threadx>
              nimble
              threadx
  )
  add_dependencies(nimble_port_threadx ra8_nimble_port_zig)
else()
  target_link_libraries(nimble_port_threadx INTERFACE nimble threadx)
endif()

set_property(GLOBAL PROPERTY RA8_NIMBLE_PORT_SOURCES "")
set_property(GLOBAL PROPERTY RA8_NIMBLE_C6LINK_PORT_SOURCES "")
