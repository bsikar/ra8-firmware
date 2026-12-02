# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Toolchain file for Renesas FPB-RA4T1 (R7FA4T1BB3CFM: Arm Cortex-M33) with ARM GNU Toolchain.
# Usage: cmake -DCMAKE_TOOLCHAIN_FILE=cmake/toolchain-ra4t1.cmake ..

set(CMAKE_SYSTEM_NAME Generic)
set(CMAKE_SYSTEM_PROCESSOR arm)

set(TOOLCHAIN_PREFIX arm-none-eabi-)

set(_ra8_pinned_tc_bin ${RA8_ARM_TOOLCHAIN_BIN}
                       /opt/arm-gnu-toolchain-15.2/bin
                       $ENV{HOME}/opt/arm-gnu-toolchain-15.2/bin
                       /opt/arm-gnu-toolchain-13.3/bin
                       $ENV{HOME}/opt/arm-gnu-toolchain-13.3/bin
)

find_program(CMAKE_C_COMPILER ${TOOLCHAIN_PREFIX}gcc HINTS ${_ra8_pinned_tc_bin} REQUIRED)
find_program(CMAKE_CXX_COMPILER ${TOOLCHAIN_PREFIX}g++ HINTS ${_ra8_pinned_tc_bin} REQUIRED)
find_program(CMAKE_ASM_COMPILER ${TOOLCHAIN_PREFIX}gcc HINTS ${_ra8_pinned_tc_bin} REQUIRED)
find_program(CMAKE_OBJCOPY ${TOOLCHAIN_PREFIX}objcopy HINTS ${_ra8_pinned_tc_bin} REQUIRED)
find_program(CMAKE_OBJDUMP ${TOOLCHAIN_PREFIX}objdump HINTS ${_ra8_pinned_tc_bin} REQUIRED)
find_program(CMAKE_SIZE ${TOOLCHAIN_PREFIX}size HINTS ${_ra8_pinned_tc_bin} REQUIRED)
find_program(CMAKE_AR ${TOOLCHAIN_PREFIX}ar HINTS ${_ra8_pinned_tc_bin} REQUIRED)
find_program(CMAKE_RANLIB ${TOOLCHAIN_PREFIX}ranlib HINTS ${_ra8_pinned_tc_bin} REQUIRED)
find_program(CMAKE_NM ${TOOLCHAIN_PREFIX}nm HINTS ${_ra8_pinned_tc_bin} REQUIRED)

set(CMAKE_C_COMPILER_WORKS 1)
set(CMAKE_CXX_COMPILER_WORKS 1)

include("${CMAKE_CURRENT_LIST_DIR}/ccache.cmake")
include("${CMAKE_CURRENT_LIST_DIR}/ra8_bootstrap.cmake")

set(RA8_PINNED_ARM_GCC_VERSION
    "15.2"
    CACHE STRING "Pinned arm-none-eabi-gcc major.minor (15.2.rel1)"
)
option(RA8_STRICT_TOOLCHAIN "Fail (not warn) when arm-none-eabi-gcc is not the pinned version" ON)
if(DEFINED ENV{RA8_STRICT_TOOLCHAIN} AND "$ENV{RA8_STRICT_TOOLCHAIN}" STREQUAL "0")
  set(RA8_STRICT_TOOLCHAIN OFF)
endif()
execute_process(
  COMMAND ${CMAKE_C_COMPILER} -dumpfullversion
  OUTPUT_VARIABLE _ra8_arm_gcc_version
  OUTPUT_STRIP_TRAILING_WHITESPACE
  RESULT_VARIABLE _ra8_arm_gcc_rc
)
if(NOT _ra8_arm_gcc_rc EQUAL 0)
  message(
    FATAL_ERROR
      "toolchain-ra4t1: '${CMAKE_C_COMPILER} -dumpfullversion' failed (rc=${_ra8_arm_gcc_rc})"
  )
endif()
string(REGEX MATCH "^[0-9]+\\.[0-9]+" _ra8_arm_gcc_mm "${_ra8_arm_gcc_version}")
if(NOT (_ra8_arm_gcc_mm STREQUAL "${RA8_PINNED_ARM_GCC_VERSION}" OR _ra8_arm_gcc_mm STREQUAL "13.3"))
  set(_ra8_tc_msg
      "arm-none-eabi-gcc is ${_ra8_arm_gcc_version} (${CMAKE_C_COMPILER}), but this "
      "project pins Arm GNU Toolchain ${RA8_PINNED_ARM_GCC_VERSION} (15.2.rel1, with 13.3.rel1 fallback)."
  )
  if(RA8_STRICT_TOOLCHAIN)
    message(FATAL_ERROR ${_ra8_tc_msg})
  else()
    message(WARNING ${_ra8_tc_msg})
  endif()
endif()

set(RA4T1_CPU_FLAGS "-mcpu=cortex-m33" "-mthumb" "-mfloat-abi=hard" "-mfpu=fpv5-sp-d16")
string(JOIN " " RA4T1_CPU_FLAGS_STR ${RA4T1_CPU_FLAGS})

set(CMAKE_C_FLAGS_INIT "${RA4T1_CPU_FLAGS_STR} -fdata-sections -ffunction-sections -DRA8_DEVICE_RA4T1")
set(CMAKE_CXX_FLAGS_INIT
    "${RA4T1_CPU_FLAGS_STR} -fdata-sections -ffunction-sections -fno-rtti -fno-exceptions -DRA8_DEVICE_RA4T1"
)
set(CMAKE_ASM_FLAGS_INIT "${RA4T1_CPU_FLAGS_STR} -DRA8_DEVICE_RA4T1")

add_compile_definitions(RA8_FREESTANDING)

set(CMAKE_EXE_LINKER_FLAGS_INIT
    "${RA4T1_CPU_FLAGS_STR} \
     -nostdlib \
     -Wl,--gc-sections \
     -Wl,--print-memory-usage"
)

set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)

message(STATUS "toolchain-ra4t1: RA4T1 (R7FA4T1BB3CFM) selected -- RA8_DEVICE_RA4T1")
