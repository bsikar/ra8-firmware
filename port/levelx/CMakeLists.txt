# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# port/levelx/CMakeLists.txt
#
# Builds the Zig glue under `port/levelx/src/` (`lx_nor_driver_ra8_xspi.zig`
# and `lx_fs_backend.zig`) and exposes `levelx_port_ra8_xspi` plus
# `RA8_LEVELX_PORT_SOURCES` / `RA8_LEVELX_FS_PORT_SOURCES`.

cmake_minimum_required(VERSION 3.20)

if(NOT DEFINED RA8_REPO_ROOT)
  get_filename_component(RA8_REPO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
endif()

include(${RA8_REPO_ROOT}/cmake/zig_package.cmake)
if(NOT DEFINED _RA8_LEVELX_VENDOR_DIR)
  ra8_zig_package_dir(levelx _RA8_LEVELX_VENDOR_DIR)
endif()
if(NOT DEFINED RA8_THREADX_ROOT)
  ra8_zig_package_dir(threadx RA8_THREADX_ROOT)
endif()
if(NOT COMMAND _ra8_zig_target_for_toolchain)
  include(${RA8_REPO_ROOT}/cmake/ra8_app/zig_libs.cmake)
endif()
if(NOT RA8_ZIG_EXECUTABLE)
  message(FATAL_ERROR "port/levelx: Zig glue requires zig on PATH")
endif()

_ra8_zig_target_for_toolchain(_lx_zig_target _lx_zig_cpu)
execute_process(
  COMMAND "${CMAKE_C_COMPILER}" -print-file-name=include
  OUTPUT_VARIABLE _lx_gcc_inc
  OUTPUT_STRIP_TRAILING_WHITESPACE
)
execute_process(
  COMMAND "${CMAKE_C_COMPILER}" -print-sysroot
  OUTPUT_VARIABLE _lx_sysroot
  OUTPUT_STRIP_TRAILING_WHITESPACE
)
set(_lx_libc_inc "${_lx_sysroot}/include")
set(_lx_zig_prefix "${CMAKE_CURRENT_BINARY_DIR}/zig/levelx_port/${_lx_zig_cpu}")
set(_lx_nor_obj "${_lx_zig_prefix}/obj/lx_nor_driver_ra8_xspi.o")
set(_lx_fs_obj "${_lx_zig_prefix}/obj/lx_fs_backend.o")

add_custom_command(
  OUTPUT "${_lx_nor_obj}" "${_lx_fs_obj}"
  COMMAND
    "${CMAKE_COMMAND}" -E env ${RA8_ZIG_EXECUTABLE} build --build-file
    "${CMAKE_CURRENT_SOURCE_DIR}/build.zig" --prefix "${_lx_zig_prefix}" --cache-dir
    "${_lx_zig_prefix}/.zig-cache" -Dtarget=${_lx_zig_target} -Dcpu=${_lx_zig_cpu}
    -Doptimize=${RA8_ZIG_OPTIMIZE} -Dlevelx-root=${_RA8_LEVELX_VENDOR_DIR}
    -Dthreadx-root=${RA8_THREADX_ROOT} -Dgcc-inc=${_lx_gcc_inc} -Dlibc-inc=${_lx_libc_inc}
  DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/build.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/build.zig.zon"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/lx_nor_driver_ra8_xspi.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/lx_fs_backend.zig"
  COMMENT "Building port/levelx Zig objects for ${_lx_zig_target} ${_lx_zig_cpu}"
  VERBATIM
)

add_custom_target(levelx_port_zig_objs DEPENDS "${_lx_nor_obj}" "${_lx_fs_obj}")
set_source_files_properties(
  "${_lx_nor_obj}" "${_lx_fs_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE
)

add_library(levelx_port_ra8_xspi INTERFACE)
target_include_directories(levelx_port_ra8_xspi INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/inc)
add_dependencies(levelx_port_ra8_xspi levelx_port_zig_objs)

set_property(GLOBAL PROPERTY RA8_LEVELX_PORT_SOURCES "${_lx_nor_obj}")
set_property(GLOBAL PROPERTY RA8_LEVELX_FS_PORT_SOURCES "${_lx_fs_obj}")
