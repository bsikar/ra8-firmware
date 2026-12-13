# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# cmake/threadx_ns.cmake
#
# Non-Secure variant of the ThreadX library (Cortex-M85), for apps that run
# the RTOS INSIDE the TrustZone Non-Secure image (Phase C of
# tz_nsc_cgc_usb). Identical sources to cmake/threadx.cmake, but compiled with
# RA8_THREADX_NON_SECURE so port/threadx/inc/tx_user.h selects TX_SINGLE_MODE_NON_SECURE
# instead of TX_SINGLE_MODE_SECURE. The consuming app's linker script routes
# this archive's sections into the NS regions.
#
# Usage from a per-app CMakeLists.txt:
#
#     include(${RA8_REPO_ROOT}/cmake/threadx_ns.cmake)
#     target_link_libraries(<app>.elf PRIVATE threadx_ns)
#
#

if(TARGET threadx_ns)
  return()
endif()

if(NOT DEFINED RA8_REPO_ROOT)
  get_filename_component(RA8_REPO_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
endif()

include(${RA8_REPO_ROOT}/cmake/zig_package.cmake)
ra8_zig_package_dir(threadx RA8_THREADX_ROOT)
set(RA8_THREADX_PORT_DIR "${RA8_REPO_ROOT}/port/threadx")
set(RA8_THREADX_M85_GNU "${RA8_THREADX_ROOT}/ports/cortex_m85/gnu")

if(NOT IS_DIRECTORY "${RA8_THREADX_M85_GNU}")
  message(FATAL_ERROR "ThreadX Cortex-M85 GNU port not found at ${RA8_THREADX_M85_GNU}")
endif()

file(GLOB RA8_THREADX_NS_COMMON_SOURCES CONFIGURE_DEPENDS "${RA8_THREADX_ROOT}/common/src/*.c")
file(GLOB RA8_THREADX_NS_PORT_ASM CONFIGURE_DEPENDS "${RA8_THREADX_M85_GNU}/src/*.S")
file(GLOB RA8_THREADX_NS_PORT_C CONFIGURE_DEPENDS "${RA8_THREADX_M85_GNU}/src/*.c")

# Drop the upstream low-level init -- replaced by the project-tuned version.
list(
  FILTER
  RA8_THREADX_NS_PORT_ASM
  EXCLUDE
  REGEX
  ".*/tx_initialize_low_level\\.S$"
)

set(RA8_THREADX_NS_PROJECT_LOW_LEVEL
    "${RA8_THREADX_PORT_DIR}/src/cortex_m85/tx_initialize_low_level.S"
)

if(NOT COMMAND _ra8_zig_target_for_toolchain)
  include("${RA8_REPO_ROOT}/cmake/ra8_app/zig_libs.cmake")
endif()
if(NOT RA8_ZIG_EXECUTABLE)
  message(FATAL_ERROR "threadx_ns: Zig port glue requires zig on PATH")
endif()
_ra8_zig_target_for_toolchain(_tx_ns_zig_target _tx_ns_zig_cpu)
execute_process(
  COMMAND "${CMAKE_C_COMPILER}" -print-file-name=include
  OUTPUT_VARIABLE _tx_ns_gcc_inc
  OUTPUT_STRIP_TRAILING_WHITESPACE
)
execute_process(
  COMMAND "${CMAKE_C_COMPILER}" -print-sysroot
  OUTPUT_VARIABLE _tx_ns_sysroot
  OUTPUT_STRIP_TRAILING_WHITESPACE
)
set(_tx_ns_libc_inc "${_tx_ns_sysroot}/include")
set(_tx_ns_zig_prefix "${CMAKE_CURRENT_BINARY_DIR}/zig/threadx_ns_port/${_tx_ns_zig_cpu}")
set(_tx_ns_zig_objs
    "${_tx_ns_zig_prefix}/obj/tx_systick_ready.o"
    "${_tx_ns_zig_prefix}/obj/fw_os_threadx.o"
)
add_custom_command(
  OUTPUT ${_tx_ns_zig_objs}
  COMMAND
    "${CMAKE_COMMAND}" -E env ${RA8_ZIG_EXECUTABLE} build --build-file
    "${RA8_THREADX_PORT_DIR}/build.zig" --prefix "${_tx_ns_zig_prefix}" --cache-dir
    "${_tx_ns_zig_prefix}/.zig-cache" -Dtarget=${_tx_ns_zig_target} -Dcpu=${_tx_ns_zig_cpu}
    -Doptimize=${RA8_ZIG_OPTIMIZE} -Dthreadx-root=${RA8_THREADX_ROOT} -Dnon-secure=true
    -Dgcc-inc=${_tx_ns_gcc_inc} -Dlibc-inc=${_tx_ns_libc_inc}
  DEPENDS
    "${RA8_THREADX_PORT_DIR}/build.zig"
    "${RA8_THREADX_PORT_DIR}/build.zig.zon"
    "${RA8_THREADX_PORT_DIR}/src/cortex_m85/tx_systick_ready.zig"
    "${RA8_THREADX_PORT_DIR}/src/fw_os_threadx.zig"
  COMMENT "Building port/threadx NS Zig objects for ${_tx_ns_zig_target} ${_tx_ns_zig_cpu}"
  VERBATIM
)
set_source_files_properties(${_tx_ns_zig_objs} PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)

add_library(
  threadx_ns STATIC
  ${RA8_THREADX_NS_COMMON_SOURCES}
  ${RA8_THREADX_NS_PORT_ASM}
  ${RA8_THREADX_NS_PORT_C}
  ${RA8_THREADX_NS_PROJECT_LOW_LEVEL}
  ${_tx_ns_zig_objs}
)

# The freestanding runtime primitives (memcpy / memset / str* / abs) that the
# kernel and the NS application call. They were three ra8_core C files listed
# above until the freestanding-primitives port moved them to Zig and deleted
# them, which left this the
# one consumer in the tree still naming them: the CPU1 image has taken them
# from ra8_core's archive since that port (cmake/ra8_add_app.cmake), and an
# app built through ra8_add_app() gets the same archive for its own core.
#
# INTERFACE, not PRIVATE: an archive is not linked into a static library, it
# is linked into the image that consumes one. Every consumer already names
# threadx_ns on its link line, so propagating it puts the archive immediately
# AFTER the kernel there, which is the order ld needs -- the undefined memcpy
# comes from libthreadx_ns.a and is satisfied by an archive that follows it.
if(NOT COMMAND ra8_zig_archive_for_cpu)
  include("${RA8_REPO_ROOT}/cmake/ra8_app/zig_libs.cmake")
endif()
ra8_zig_archive_for_cpu(
  _ra8_core_ns_archive
  LIB
  ra8_core
  CPU
  cortex_m85
  FLOAT
  hard
)
add_custom_target(threadx_ns_zig_ra8_core DEPENDS ${_ra8_core_ns_archive})
add_dependencies(threadx_ns threadx_ns_zig_ra8_core)
target_link_libraries(threadx_ns INTERFACE ${_ra8_core_ns_archive})

ra8_zig_archive_for_cpu(
  _ra8_arch_ns_archive
  LIB
  ra8_arch
  DIR
  arch/armv8m
  CPU
  cortex_m85
  FLOAT
  hard
)
add_custom_target(threadx_ns_zig_ra8_arch DEPENDS ${_ra8_arch_ns_archive})
add_dependencies(threadx_ns threadx_ns_zig_ra8_arch)
target_link_libraries(threadx_ns INTERFACE ${_ra8_arch_ns_archive})

target_include_directories(
  threadx_ns SYSTEM PUBLIC "${RA8_THREADX_ROOT}/common/inc" "${RA8_THREADX_M85_GNU}/inc"
)
target_include_directories(threadx_ns PUBLIC "${RA8_THREADX_PORT_DIR}/inc")
target_include_directories(
  threadx_ns PRIVATE "${RA8_REPO_ROOT}/arch/armv8m/inc" "${RA8_REPO_ROOT}/libs/ra8_core/inc"
)

# fw_os_threadx.c binds the libs/if `fw_os` port contract onto ThreadX, the
# same unit cmake/threadx.cmake compiles for the Secure world, so this target
# needs the seam's headers too. PUBLIC for the same reason as there: an NS app
# TU that includes "ra8_threadx.h" resolves fw_if_clock.h without restating it.
target_include_directories(threadx_ns PUBLIC "${RA8_REPO_ROOT}/libs/if/inc")

# RA8_THREADX_NON_SECURE flips tx_user.h to TX_SINGLE_MODE_NON_SECURE. PUBLIC so
# the consuming app's TUs (ns_main.c) see the same kernel-option view.
target_compile_definitions(threadx_ns PUBLIC TX_INCLUDE_USER_DEFINE_FILE RA8_THREADX_NON_SECURE)

target_link_options(
  threadx_ns INTERFACE -Wl,--undefined=_tx_timer_interrupt
  -Wl,--undefined=g_ra8_threadx_systick_ready
)

# Quiet only the upstream C sources. Keep the first-party SysTick glue on the
# project warning profile, and do not pass compiler warning flags to assembly.
set_source_files_properties(
  ${RA8_THREADX_NS_COMMON_SOURCES} ${RA8_THREADX_NS_PORT_C} PROPERTIES COMPILE_OPTIONS ""
)

message(STATUS "ThreadX-NS: threadx_ns target configured (TX_SINGLE_MODE_NON_SECURE)")
