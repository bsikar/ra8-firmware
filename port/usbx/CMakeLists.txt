# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# port/usbx/CMakeLists.txt
#
# Builds the Zig USBX middleware glue (`ux_dcd_ra8_usb.zig` and
# `ux_device_class_storage_inquiry.zig`) and exposes the `usbx_port_ra8_usb`
# interface library + `RA8_USBX_PORT_SOURCES` global property.

cmake_minimum_required(VERSION 3.20)

if(NOT DEFINED RA8_REPO_ROOT)
  get_filename_component(RA8_REPO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
endif()

include(${RA8_REPO_ROOT}/cmake/usbx_port_zig.cmake)

ra8_build_usbx_port_zig(
  TARGET_NAME usbx_port_zig_objs
  OUTPUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/zig/usbx_port"
  OUT_DCD_OBJ _ux_dcd_obj
  OUT_INQ_OBJ _ux_inq_obj
  UX_MAX_SLAVE_LUN "${RA8_USBX_MAX_PERIPHERAL_LUN}"
  UX_REQUEST_DATA_MAX_LENGTH "${RA8_USBX_REQUEST_DATA_MAX_LENGTH}"
)

add_library(usbx_port_ra8_usb INTERFACE)
target_include_directories(usbx_port_ra8_usb INTERFACE ${CMAKE_CURRENT_SOURCE_DIR}/inc)
add_dependencies(usbx_port_ra8_usb usbx_port_zig_objs)

set_property(
  GLOBAL
  PROPERTY RA8_USBX_PORT_SOURCES "${_ux_dcd_obj}" "${_ux_inq_obj}"
)