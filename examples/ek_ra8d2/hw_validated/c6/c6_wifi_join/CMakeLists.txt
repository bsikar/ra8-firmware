# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Per-app CMake stub for `c6_wifi_join`. The shared cmake/ra8_add_app.cmake
# recipe does the heavy lifting; this file names the app + its deps, then
# splices in the C6 NetX Duo driver, the vendored DHCP client and the shared
# runtime provisioning parser.
#
# Standalone:  cmake -S . -B build -DCMAKE_TOOLCHAIN_FILE=<repo>/cmake/toolchain-ra8d2.cmake
# Embedded:    pulled in by the top-level CMakeLists via add_subdirectory().
#
#
cmake_minimum_required(VERSION 3.20)

get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
if(NOT _ra8_has_parent)
  project(c6_wifi_join LANGUAGES C ASM)
endif()

# Find the repo root from this app dir, depth-independent.
set(_d "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_d}/cmake/ra8_add_app.cmake" AND NOT "${_d}" STREQUAL "/")
  get_filename_component(_d "${_d}" DIRECTORY)
endwhile()
include("${_d}/cmake/ra8_add_app.cmake")

# USES pulls in ThreadX, NetX Duo (the IP stack the DHCP client sits on) and the
# vendored esp-hosted host driver plus its RA8 port. LIBS globs the board layer
# in so the app reads its pin map from the board, plus ra8_c6link -- the facade
# the join runs through -- and ra8_wifi, whose header c6_join_net.c and the
# port's ra8_ipif.h include. `USES netxduo` also links the on-chip Ethernet driver
# (`netxduo_port_ra8_eth`); that driver is dead-stripped here because this app
# names `nx_ether_driver_c6` to `nx_ip_create` instead.
set(RA8_APP_EXTRA_ZIG_LIBS
    "ra8_net_provision|${_d}/examples/ek_ra8d2/common/network_provision"
)
ra8_add_app(
  NAME c6_wifi_join
  THREADX_HEAP SDRAM
  STACK_BYTES 8192
  DESCRIPTION "Join the bench Wi-Fi over the ESP32-C6 and get an IP by DHCP"
  USES rtos_tx_compat netxduo esp_hosted
  LIBS ra8_board_ek_ra8d2 ra8_c6link ra8_wifi
)

if(TARGET c6_wifi_join.elf)
  # The wireless NetX Duo driver bridges onto ra8_c6link; the DHCP client is not
  # part of the netxduo core glob (it lives under addons/dhcp), so name it here.
  get_property(_c6_nx_src GLOBAL PROPERTY RA8_NETXDUO_C6_PORT_SOURCES)
  include(${_d}/cmake/zig_package.cmake)
  ra8_zig_package_dir(netxduo _nx_dir)
  set(_dhcp_src "${_nx_dir}/addons/dhcp/nxd_dhcp_client.c")
  target_sources(c6_wifi_join.elf PRIVATE ${_c6_nx_src} "${_dhcp_src}")
  target_include_directories(
    c6_wifi_join.elf PRIVATE "${_d}/examples/ek_ra8d2/common/network_provision/inc"
                             "${_d}/libs/ra8_zig_tcpip/inc" "${_nx_dir}/addons/dhcp"
  )
  # c6_join_net.c binds through ra8_ipif / ra8_ipif_wifi in port/netxduo, the
  # same bring-up wifi_hal_join uses; netxduo_ipif_wifi pulls in netxduo_ipif
  # and netxduo_port_c6, so one target names all three.
  get_property(_ipif_src GLOBAL PROPERTY RA8_NETXDUO_IPIF_SOURCES)
  get_property(_ipif_wifi_src GLOBAL PROPERTY RA8_NETXDUO_IPIF_WIFI_SOURCES)
  target_sources(c6_wifi_join.elf PRIVATE ${_ipif_src} ${_ipif_wifi_src})
  target_link_libraries(c6_wifi_join.elf PRIVATE netxduo_ipif_wifi)
  # Vendored SOUP. All three names were measured on nxd_dhcp_client.c under the
  # pinned cross toolchain arm-none-eabi-gcc 13.3.1 at -O0 by removing one at a
  # time with the others still applied: -Wdiscarded-qualifiers fires where the
  # DHCP option walker assigns a const UCHAR* into a plain UCHAR*,
  # -Wcast-align on its four-byte option reads through a UCHAR*, and
  # -Wcast-qual on the same const-dropping cast. None is redundant with
  # cmake/netxduo.cmake: that object library has no warning profile at all,
  # whereas this TU is compiled INTO the app and therefore meets the full
  # -Wall -Wextra -Werror project profile.
  set(_dhcp_warnings
      -Wno-discarded-qualifiers # NetX Duo DHCP assigns a const option cursor to its mutable cursor.
      -Wno-cast-align # NetX Duo DHCP reads four-byte options through its byte cursor.
      -Wno-cast-qual # NetX Duo DHCP deliberately drops const from its option cursor.
  )
  set_source_files_properties("${_dhcp_src}" PROPERTIES COMPILE_OPTIONS "${_dhcp_warnings}")
endif()
