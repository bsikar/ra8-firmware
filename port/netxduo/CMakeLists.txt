# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# port/netxduo/CMakeLists.txt
#
# Builds the Zig NetX Duo middleware glue (`nx_ether_driver_ra8_eth.zig`,
# `nx_ether_driver_c6.zig`, `ra8_ipif.zig`, `ra8_ipif_wifi.zig`) and exposes the
# matching INTERFACE libraries + `RA8_NETXDUO_*_SOURCES` global properties.

cmake_minimum_required(VERSION 3.20)

if(NOT DEFINED RA8_REPO_ROOT)
  get_filename_component(RA8_REPO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
endif()

include(${RA8_REPO_ROOT}/cmake/zig_package.cmake)
ra8_zig_package_dir(netxduo _ra8_netxduo_dir)
if(NOT DEFINED RA8_THREADX_ROOT)
  ra8_zig_package_dir(threadx RA8_THREADX_ROOT)
endif()
if(NOT COMMAND _ra8_zig_target_for_toolchain)
  include(${RA8_REPO_ROOT}/cmake/ra8_app/zig_libs.cmake)
endif()
if(NOT RA8_ZIG_EXECUTABLE)
  message(FATAL_ERROR "port/netxduo: Zig glue requires zig on PATH")
endif()

_ra8_zig_target_for_toolchain(_nx_zig_target _nx_zig_cpu)
execute_process(
  COMMAND "${CMAKE_C_COMPILER}" -print-file-name=include
  OUTPUT_VARIABLE _nx_gcc_inc
  OUTPUT_STRIP_TRAILING_WHITESPACE
)
execute_process(
  COMMAND "${CMAKE_C_COMPILER}" -print-sysroot
  OUTPUT_VARIABLE _nx_sysroot
  OUTPUT_STRIP_TRAILING_WHITESPACE
)
set(_nx_libc_inc "${_nx_sysroot}/include")
set(_nx_zig_prefix "${CMAKE_CURRENT_BINARY_DIR}/zig/netxduo_port/${_nx_zig_cpu}")
set(_nx_ra8_eth_obj "${_nx_zig_prefix}/obj/nx_ether_driver_ra8_eth.o")
set(_nx_c6_obj "${_nx_zig_prefix}/obj/nx_ether_driver_c6.o")
set(_nx_ipif_obj "${_nx_zig_prefix}/obj/ra8_ipif.o")
set(_nx_ipif_wifi_obj "${_nx_zig_prefix}/obj/ra8_ipif_wifi.o")

add_custom_command(
  OUTPUT "${_nx_ra8_eth_obj}" "${_nx_c6_obj}" "${_nx_ipif_obj}" "${_nx_ipif_wifi_obj}"
  COMMAND
    "${CMAKE_COMMAND}" -E env ${RA8_ZIG_EXECUTABLE} build --build-file
    "${CMAKE_CURRENT_SOURCE_DIR}/build.zig" --prefix "${_nx_zig_prefix}" --cache-dir
    "${_nx_zig_prefix}/.zig-cache" -Dtarget=${_nx_zig_target} -Dcpu=${_nx_zig_cpu}
    -Doptimize=${RA8_ZIG_OPTIMIZE} -Dnetxduo-root=${_ra8_netxduo_dir}
    -Dthreadx-root=${RA8_THREADX_ROOT} -Dgcc-inc=${_nx_gcc_inc} -Dlibc-inc=${_nx_libc_inc}
  DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/build.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/build.zig.zon"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/internal/nx_ether_common.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/nx_ether_driver_ra8_eth.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/nx_ether_driver_c6.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/ra8_ipif.zig"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/ra8_ipif_wifi.zig"
  COMMENT "Building port/netxduo Zig objects for ${_nx_zig_target} ${_nx_zig_cpu}"
  VERBATIM
)

add_custom_target(
  netxduo_port_zig_objs
  DEPENDS "${_nx_ra8_eth_obj}" "${_nx_c6_obj}" "${_nx_ipif_obj}" "${_nx_ipif_wifi_obj}"
)
set_source_files_properties(
  "${_nx_ra8_eth_obj}" "${_nx_c6_obj}" "${_nx_ipif_obj}" "${_nx_ipif_wifi_obj}"
  PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE
)

add_library(netxduo_port_ra8_eth INTERFACE)
target_include_directories(netxduo_port_ra8_eth INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/inc)
add_dependencies(netxduo_port_ra8_eth netxduo_port_zig_objs)
set_property(GLOBAL PROPERTY RA8_NETXDUO_PORT_SOURCES "${_nx_ra8_eth_obj}")

add_library(netxduo_port_c6 INTERFACE)
target_include_directories(netxduo_port_c6 INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/inc)
add_dependencies(netxduo_port_c6 netxduo_port_zig_objs)
set_property(GLOBAL PROPERTY RA8_NETXDUO_C6_PORT_SOURCES "${_nx_c6_obj}")

add_library(netxduo_ipif INTERFACE)
target_include_directories(
  netxduo_ipif INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/inc
                         ${CMAKE_CURRENT_SOURCE_DIR}/../../libs/ra8_core/inc
                         ${CMAKE_CURRENT_SOURCE_DIR}/../../libs/ra8_wifi/inc
                         ${_ra8_netxduo_dir}/addons/dhcp
)
add_dependencies(netxduo_ipif netxduo_port_zig_objs)
set_property(GLOBAL PROPERTY RA8_NETXDUO_IPIF_SOURCES "${_nx_ipif_obj}")

add_library(netxduo_ipif_wifi INTERFACE)
target_link_libraries(netxduo_ipif_wifi INTERFACE netxduo_ipif netxduo_port_c6)
target_include_directories(
  netxduo_ipif_wifi INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/inc
                              ${CMAKE_CURRENT_SOURCE_DIR}/../../libs/ra8_c6link/inc
)
add_dependencies(netxduo_ipif_wifi netxduo_port_zig_objs)
set_property(GLOBAL PROPERTY RA8_NETXDUO_IPIF_WIFI_SOURCES "${_nx_ipif_wifi_obj}")
