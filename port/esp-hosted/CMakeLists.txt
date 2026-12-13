# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# port/esp-hosted/CMakeLists.txt
#
# Defines `esp_hosted_port_ra8_spi`, building the Zig implementation in src/ into
# `libra8_esp_hosted_port.a` for the RA8D2 Cortex-M85 + ThreadX target.

cmake_minimum_required(VERSION 3.20)

add_library(esp_hosted_port_ra8_spi INTERFACE)

get_filename_component(_RA8_ESP_HOSTED_PORT_REPO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)

if(NOT ZIG_EXECUTABLE)
  find_program(ZIG_EXECUTABLE NAMES zig)
endif()
if(NOT ZIG_EXECUTABLE)
  message(FATAL_ERROR "port/esp-hosted requires zig on PATH")
endif()

if(DEFINED ENV{ZIG_GLOBAL_CACHE_DIR} AND NOT "$ENV{ZIG_GLOBAL_CACHE_DIR}" STREQUAL "")
  set(_ra8_esph_global_cache "$ENV{ZIG_GLOBAL_CACHE_DIR}")
elseif(CMAKE_HOST_UNIX AND IS_DIRECTORY "/tmp")
  set(_ra8_esph_global_cache "/tmp/ra8-zig-cache/global")
else()
  set(_ra8_esph_global_cache "${CMAKE_BINARY_DIR}/zig-global-cache")
endif()

set(_ra8_esph_prefix "${CMAKE_CURRENT_BINARY_DIR}/zig_out")
set(_ra8_esph_local_cache "${CMAKE_CURRENT_BINARY_DIR}/.zig-cache")
set(_ra8_esph_archive "${_ra8_esph_prefix}/lib/libra8_esp_hosted_port.a")

file(
  GLOB_RECURSE
  _ra8_esph_zig_sources
  CONFIGURE_DEPENDS
  "${CMAKE_CURRENT_SOURCE_DIR}/src/*.zig"
  "${CMAKE_CURRENT_SOURCE_DIR}/build.zig"
  "${CMAKE_CURRENT_SOURCE_DIR}/build.zig.zon"
)

add_custom_command(
  OUTPUT "${_ra8_esph_archive}"
  COMMAND
    "${CMAKE_COMMAND}" -E env "ZIG_GLOBAL_CACHE_DIR=${_ra8_esph_global_cache}" "${ZIG_EXECUTABLE}"
    build -Dwith-port-archive=true -Dtarget=thumb-freestanding-eabihf -Dcpu=cortex_m85+fp_armv8d16sp
    -Doptimize=ReleaseSmall "-Dra8-root=${_RA8_ESP_HOSTED_PORT_REPO_ROOT}"
    "-Desp-hosted-root=${_RA8_ESP_HOSTED_VENDOR_DIR}" "-Dprotobuf-c-root=${_RA8_PROTOBUF_C_DIR}"
    "-Dthreadx-root=${RA8_THREADX_ROOT}" --prefix "${_ra8_esph_prefix}" --cache-dir
    "${_ra8_esph_local_cache}"
  DEPENDS ${_ra8_esph_zig_sources}
  WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
  COMMENT "Building Zig esp-hosted port archive for thumb-freestanding-eabihf"
  VERBATIM
)

add_custom_target(ra8_esp_hosted_port_zig_library ALL DEPENDS "${_ra8_esph_archive}")
add_library(ra8_esp_hosted_port_zig STATIC IMPORTED GLOBAL)
set_target_properties(ra8_esp_hosted_port_zig PROPERTIES IMPORTED_LOCATION "${_ra8_esph_archive}")
add_dependencies(ra8_esp_hosted_port_zig ra8_esp_hosted_port_zig_library)

target_include_directories(
  esp_hosted_port_ra8_spi
  INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/inc
            ${CMAKE_CURRENT_SOURCE_DIR}/inc/idf_compat
            ${CMAKE_CURRENT_SOURCE_DIR}/src
            ${_RA8_ESP_HOSTED_PORT_REPO_ROOT}/libs/ra8_io/inc
            ${_RA8_ESP_HOSTED_PORT_REPO_ROOT}/libs/ra8_c6link/inc
)

target_link_libraries(esp_hosted_port_ra8_spi INTERFACE esp_hosted threadx)

set_property(GLOBAL PROPERTY RA8_ESP_HOSTED_PORT_SOURCES "")
set_property(GLOBAL PROPERTY RA8_ESP_HOSTED_PORT_ARCHIVE ra8_esp_hosted_port_zig)
set_property(GLOBAL PROPERTY RA8_ESP_HOSTED_PORT_ZIG_LIBS ra8_io)
