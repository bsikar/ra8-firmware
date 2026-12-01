# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# cmake/tflite_micro.cmake
#
# Top-level integration for the vendored TensorFlow Lite for Microcontrollers
# (TFLite-micro) inference runtime on the RA8 family (Cortex-M85). This is the
# on-device inference engine for the RA8P1 Ethos-U55 NPU story: it parses a
# Vela-compiled .tflite model (FlatBuffer), plans the tensor arena, and drives
# the operator graph. The Ethos-U custom operator is the hand-off point to the
# NPU.
#
# The runtime is SOUP, pinned in build.zig.zon, built as a LEAN subset
# (cmake/tflite_micro_sources.cmake):
#
#   * tflite_micro (build.zig.zon)   -- MicroInterpreter + MicroAllocator + the
#     op resolver + a modest reference-kernel set (CONV_2D, DEPTHWISE_CONV_2D,
#     FULLY_CONNECTED, ADD, MUL, RESHAPE, SOFTMAX, AVERAGE_POOL_2D,
#     MAX_POOL_2D) + the Ethos-U custom-op stub. Audio/FFT (signal/, kissfft),
#     the CMSIS-NN / Xtensa / ARC optimized kernel ports, and every unused
#     kernel are omitted.
#
#     Nine builtins, not eight: the glob below takes whole files, and the one
#     vendored `kernels/pooling.cc` registers MAX_POOL_2D next to
#     AVERAGE_POOL_2D, so both have been linkable since the subset was
#     vendored. That set is the CPU-fallback surface for a Vela-lowered graph
#     (the Ethos-U55 runtime), so it is pinned by a test rather than by this comment:
#     tests/misc/src/test_ra8_tflm_op_subset.cc.
#   * flatbuffers (build.zig.zon)    -- the FlatBuffer read-path headers the
#     .tflite model format needs (headers only; no compiler/codegen).
#   * gemmlowp (build.zig.zon)       -- fixed-point math headers the quantized
#     reference kernels depend on.
#   * ruy (build.zig.zon)            -- the profiler instrumentation stub header
#     the kernel utilities include (no ruy GEMM backend).
#
# Exposes the RA8_USE_TFLITE_MICRO option; when ON, this file:
#
#   1. Enables the C++ language (the top-level firmware project is C + ASM only;
#      TFLite-micro is C++17).
#   2. Compiles the vendored *.cc into a single tflite_micro_objs OBJECT library
#      so apps splice the objects directly into their final ELF without dragging
#      the vendored include tree into the rest of the build.
#   3. Publishes a consumer-facing tflite_micro INTERFACE target carrying the
#      include directories and the TF_LITE_STATIC_MEMORY define.
#
# Apps that want inference link against tflite_micro; include dirs and defines
# flow through the interface target.
#
# The Phase 2 integration replaces the vendored Ethos-U registration stub with
# the first-party libs/ra8_hal/src/ra8_ethosu_kernel.cc implementation, which
# dispatches through the ra8_npu driver instead of Arm's ethos-u-core-driver.
# See docs/SOUP/tflite-micro.md.
#
#

# Idempotency guard.
if(DEFINED _RA8_TFLITE_MICRO_INCLUDED)
  return()
endif()
set(_RA8_TFLITE_MICRO_INCLUDED TRUE)

option(RA8_USE_TFLITE_MICRO "Enable the vendored TFLite-micro inference runtime" OFF)

if(NOT RA8_USE_TFLITE_MICRO)
  return()
endif()

# TFLite-micro is C++17. The top-level firmware project declares only C + ASM,
# so enable C++ here for any consumer that pulls this file in.
enable_language(CXX)

# Resolve the repo root so this file works whether it is included from the
# top-level CMakeLists.txt or from a standalone per-app build.
get_filename_component(_RA8_TFLM_REPO_ROOT "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
include(${_RA8_TFLM_REPO_ROOT}/cmake/ra8_warnings.cmake)

# TFLite-micro, FlatBuffers, gemmlowp and ruy are pinned upstream tarballs in
# build.zig.zon.
include(${_RA8_TFLM_REPO_ROOT}/cmake/zig_package.cmake)
ra8_zig_package_dir(tflite_micro _RA8_TFLM_DIR)
ra8_zig_package_dir(flatbuffers _RA8_FLATB_DIR)
ra8_zig_package_dir(gemmlowp _RA8_GEMMLOWP_DIR)
ra8_zig_package_dir(ruy _RA8_RUY_DIR)

if(NOT EXISTS "${_RA8_TFLM_DIR}/tensorflow/lite/micro/micro_interpreter.h")
  message(FATAL_ERROR "RA8_USE_TFLITE_MICRO=ON but the TFLite-micro tree is missing at "
                      "${_RA8_TFLM_DIR}."
  )
endif()

if(NOT EXISTS "${_RA8_FLATB_DIR}/include/flatbuffers/flatbuffers.h")
  message(
    FATAL_ERROR "RA8_USE_TFLITE_MICRO=ON but the FlatBuffers tree is missing at "
                "${_RA8_FLATB_DIR}. TFLite-micro's model format needs the FlatBuffer " "headers."
  )
endif()

if(NOT EXISTS "${_RA8_GEMMLOWP_DIR}/fixedpoint/fixedpoint.h")
  message(FATAL_ERROR "RA8_USE_TFLITE_MICRO=ON but the gemmlowp tree is missing at "
                      "${_RA8_GEMMLOWP_DIR}. The quantized reference kernels need it."
  )
endif()

if(NOT EXISTS "${_RA8_RUY_DIR}/ruy/profiler/instrumentation.h")
  message(FATAL_ERROR "RA8_USE_TFLITE_MICRO=ON but the ruy tree is missing at "
                      "${_RA8_RUY_DIR}. The kernel utilities include its profiler stub."
  )
endif()

# ---------------------------------------------------------------------------
# Source list -- the LEAN subset's *.cc compile into one OBJECT library.
# ---------------------------------------------------------------------------
include(${_RA8_TFLM_REPO_ROOT}/cmake/tflite_micro_sources.cmake)
set(_RA8_TFLM_SOURCES ${RA8_TFLM_LEAN_SOURCES})
list(TRANSFORM _RA8_TFLM_SOURCES PREPEND "${_RA8_TFLM_DIR}/")

# Ethos-U operator: DROP the vendored portable stub (kernels/ethosu.cc, which
# returns nullptr from Register_ETHOSU) and compile the first-party kernel
# libs/ra8_hal/src/ra8_ethosu_kernel.cc in its place. The first-party kernel
# dispatches the Ethos-U55 command stream to the NPU through ra8_ethosu_shim /
# ra8_npu, so MicroInterpreter resolves the "ethos-u" custom op to real NPU work
# instead of the stub. Swapping which file provides Register_ETHOSU is a SOUP
# file-selection change (the only sanctioned deviation from vendored content --
# see docs/SOUP/tflite-micro.md "Phase 2").
list(
  FILTER
  _RA8_TFLM_SOURCES
  EXCLUDE
  REGEX
  "tensorflow/lite/micro/kernels/ethosu\\.cc$"
)
set(_RA8_TFLM_VENDOR_SOURCES ${_RA8_TFLM_SOURCES})
list(APPEND _RA8_TFLM_SOURCES "${_RA8_TFLM_REPO_ROOT}/libs/ra8_hal/src/ra8_ethosu_kernel.cc")

add_library(tflite_micro_objs OBJECT ${_RA8_TFLM_SOURCES})

# Include roots: the tflite-micro tree root (for "tensorflow/..." includes),
# the FlatBuffer include dir (for "flatbuffers/..."), the gemmlowp root (for
# "fixedpoint/...") and the ruy root (for "ruy/profiler/...").
target_include_directories(
  tflite_micro_objs SYSTEM PUBLIC ${_RA8_TFLM_DIR} ${_RA8_FLATB_DIR}/include ${_RA8_GEMMLOWP_DIR}
                                  ${_RA8_RUY_DIR}
)

# The first-party Ethos-U kernel (ra8_ethosu_kernel.cc) added above needs the
# first-party HAL headers -- ra8_device.h (RA8_HAS_NPU gate), ra8_ethosu_shim.h,
# ra8_npu_regs.h, ra8_ethosu_kernel.h. PRIVATE: only this object library compiles
# the kernel, so consumers do not inherit the HAL include path from here.
target_include_directories(
  tflite_micro_objs PRIVATE ${_RA8_TFLM_REPO_ROOT}/arch/armv8m/inc
                            ${_RA8_TFLM_REPO_ROOT}/libs/ra8_core/inc
                            ${_RA8_TFLM_REPO_ROOT}/soc/ra8/inc
                            ${_RA8_TFLM_REPO_ROOT}/libs/ra8_hal/inc
)

# TFLite-micro is a static-memory build: TF_LITE_STATIC_MEMORY switches the
# runtime to the no-malloc arena allocator path (NASA Rule 3 friendly).
target_compile_definitions(tflite_micro_objs PUBLIC TF_LITE_STATIC_MEMORY)

# C++17, no RTTI / no exceptions (already set by the toolchain CXX flags, pinned
# here so a host-side or non-toolchain consumer still gets them). Function-local
# static guards are disabled: the runtime is single-threaded on the MCU and the
# thread-safe-statics guard drags in __cxa_guard_* from libsupc++.
set_target_properties(
  tflite_micro_objs
  PROPERTIES CXX_STANDARD 17
             CXX_STANDARD_REQUIRED ON
             CXX_EXTENSIONS OFF
)
target_compile_options(
  tflite_micro_objs PRIVATE -fno-rtti -fno-exceptions -fno-threadsafe-statics -fno-use-cxa-atexit
)

# Hold the first-party Ethos-U kernel to the project warning profile. Quiet
# only the vendored TFLite Micro sources, and disable strict aliasing only on
# those SOUP translation units because their kernels type-pun through tensor
# byte buffers.
#
# Every name below was measured, not assumed: each was removed on its own, with
# the others still applied, across all 58 vendored .cc TUs built by
# examples/ra8p1_foundation/npu_infer under the pinned cross toolchain
# arm-none-eabi-gcc 13.3.1. Four fire and are kept with the diagnostic named.
# The fifth, -Wno-float-conversion, fired on nothing once -Wno-conversion was
# still in place -- gcc's -Wconversion subsumes it for C++ as it does for C --
# so it is deleted rather than carried as an unexamined "vendored" flag.
ra8_target_enable_project_warnings(tflite_micro_objs)
set(_ra8_wno_6
    -Wno-conversion # core/api/tensor_utils.cc int -> char; covers float-conversion
    -Wno-unused-parameter # core/api/flatbuffer_conversions.cc unused 'op' formal
    -Wno-cast-align # micro/memory_planner/greedy_memory_planner.cc buffer downcast
    -Wno-undef # kernels/internal/common.cc tests undefined TFLITE_SINGLE_ROUNDING
    -fno-strict-aliasing
)
set_source_files_properties(${_RA8_TFLM_VENDOR_SOURCES} PROPERTIES COMPILE_OPTIONS "${_ra8_wno_6}")

# Public-facing INTERFACE target. Apps link this; everything else flows through.
add_library(tflite_micro INTERFACE)
target_sources(tflite_micro INTERFACE $<TARGET_OBJECTS:tflite_micro_objs>)
target_include_directories(
  tflite_micro SYSTEM INTERFACE ${_RA8_TFLM_DIR} ${_RA8_FLATB_DIR}/include ${_RA8_GEMMLOWP_DIR}
                                ${_RA8_RUY_DIR}
)
target_compile_definitions(tflite_micro INTERFACE TF_LITE_STATIC_MEMORY)

message(STATUS "TFLite-micro enabled: ${_RA8_TFLM_DIR}")
message(STATUS "  FlatBuffers:        ${_RA8_FLATB_DIR}")
message(STATUS "  gemmlowp:           ${_RA8_GEMMLOWP_DIR}")
message(STATUS "  ruy:                ${_RA8_RUY_DIR}")
