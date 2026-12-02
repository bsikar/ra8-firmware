# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Toolchain file for Renesas FPB-RA8E1 (R7FA8E1AFDCFB: Arm Cortex-M85) with ARM GNU Toolchain.
# Usage: cmake -DCMAKE_TOOLCHAIN_FILE=cmake/toolchain-ra8e1.cmake ..

include(${CMAKE_CURRENT_LIST_DIR}/toolchain-ra8d2.cmake)

set(CMAKE_C_FLAGS_INIT "${CMAKE_C_FLAGS_INIT} -DRA8_DEVICE_RA8E1")
set(CMAKE_CXX_FLAGS_INIT "${CMAKE_CXX_FLAGS_INIT} -DRA8_DEVICE_RA8E1")
set(CMAKE_ASM_FLAGS_INIT "${CMAKE_ASM_FLAGS_INIT} -DRA8_DEVICE_RA8E1")

message(STATUS "toolchain-ra8e1: RA8E1 (R7FA8E1AFDCFB) selected -- RA8_DEVICE_RA8E1")
