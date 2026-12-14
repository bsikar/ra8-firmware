# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Per-app CMakeLists for dfu_bootloader (immutable USB-DFU MRAM bootloader).
#
# The first 128 KiB of code-MRAM. At reset it boots the valid application slot
# (software A/B select + jump) or, when no slot is valid (or a trigger is set),
# brings up the USBX DFU device on USB-FS and programs the inactive slot. Uses
# the controller-agnostic libs/ra8_dfu core.
#
#
cmake_minimum_required(VERSION 3.20)

# A standalone `cmake -S . -B build` makes this file the top-level
# listfile, which CMake requires to contain a literal, direct project()
# call. The aggregate repo-root build instead pulls this app in via
# add_subdirectory() (project() is already called at the root), so guard on
# PARENT_DIRECTORY to avoid a redundant nested sub-project. ra8_add_app()
# below re-runs project() in the standalone case to apply the shared VERSION
# and the app description.
get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
if(NOT _ra8_has_parent)
  project(dfu_bootloader LANGUAGES C ASM)
endif()
set(_d "${CMAKE_CURRENT_SOURCE_DIR}")
while(NOT EXISTS "${_d}/cmake/ra8_add_app.cmake" AND NOT "${_d}" STREQUAL "/")
  get_filename_component(_d "${_d}" DIRECTORY)
endwhile()
include("${_d}/cmake/ra8_add_app.cmake")
ra8_add_app(
  NAME dfu_bootloader
  STACK_BYTES 32768
  DESCRIPTION
    "Immutable USB-DFU MRAM bootloader: A/B slot boot + jump, or DFU the inactive slot over USB-FS"
  USES rtos_tx_compat usbx
  LIBS ra8_dfu_device
       ra8_dfu
       ra8_psa_crypto
       ra8_rot_launch
       ra8_rot
       THREADX_HEAP
       SDRAM
       MRAM_LENGTH
       128K
       SRAM_TEXT
       ra8_flash.c
)

# --- Root of Trust (RA8_ENABLE_ROOT_OF_TRUST): authenticate every launched slot --
# The copy-to-run launch gate (ra8_dfu_launch) verifies the slot's ECDSA-P256 +
# SHA-256 signature and the hardware ARC_SEC anti-rollback counter BEFORE copying the
# image to the SRAM run base -- default-deny on any failure. The verifier and
# the anti-rollback counter are Zig and arrive as the ra8_rot
# archive named in LIBS above; the gate itself is Zig too and arrives
# as ra8_rot_launch, and ra8_rsip (software SHA-256) via ra8_hal. This block
# links the real tf-psa-crypto backend through the shared recipe in
# cmake/tf_psa_crypto.cmake (the one secure_boot_hil uses to prove the
# mechanism on silicon), adds the p256-m ECDSA driver, and turns the gate on.
# The bootloader's src/psa_verify_rng.c provides a FAIL-CLOSED external-RNG
# hook (verify draws no randomness).
include(${_d}/cmake/tf_psa_crypto.cmake)
ra8_add_tf_psa_crypto(
  tfpsa_dfu
  CONFIG
  "tf_psa_crypto_config_dfu.h"
  CONFIG_INCLUDE_DIRS
  ${CMAKE_CURRENT_SOURCE_DIR}/inc
  P256M
)

target_link_libraries(dfu_bootloader.elf PRIVATE tfpsa_dfu)
target_compile_definitions(dfu_bootloader.elf PRIVATE RA8_ENABLE_ROOT_OF_TRUST)
target_include_directories(
  dfu_bootloader.elf PRIVATE ${_d}/libs/ra8_psa_crypto/inc ${_d}/libs/ra8_dfu/inc
)

# Opt-in non-OTP development decryption key header for EIL/HIL verification
# (emitted by scripts/secrets/dfu_enc_key_provision.py --dev-key-c). Left
# empty in all default and production builds so allow_dev stays 0.
set(RA8_DFU_ENC_DEV_KEY_HEADER
    ""
    CACHE FILEPATH
          "Opt-in dev decryption key header for non-OTP EIL/HIL tests (empty in production)"
)
set(_dfu_key_deps "${CMAKE_CURRENT_SOURCE_DIR}/cmake/gen_dev_key_zig.py")
if(NOT "${RA8_DFU_ENC_DEV_KEY_HEADER}" STREQUAL "")
  if(RA8_PRODUCTION_BUILD OR CMAKE_BUILD_TYPE STREQUAL "Release")
    message(
      FATAL_ERROR "RA8_DFU_ENC_DEV_KEY_HEADER is forbidden in Release / RA8_PRODUCTION_BUILD builds"
    )
  endif()
  if(NOT EXISTS "${RA8_DFU_ENC_DEV_KEY_HEADER}")
    message(FATAL_ERROR "RA8_DFU_ENC_DEV_KEY_HEADER not found: ${RA8_DFU_ENC_DEV_KEY_HEADER}")
  endif()
  list(APPEND _dfu_key_deps "${RA8_DFU_ENC_DEV_KEY_HEADER}")
endif()

if(CMAKE_C_COMPILER_ID STREQUAL "GNU" AND CMAKE_SYSTEM_NAME STREQUAL "Generic")
  find_package(Python3 REQUIRED COMPONENTS Interpreter)
  if(NOT RA8_ZIG_EXECUTABLE)
    find_program(RA8_ZIG_EXECUTABLE zig)
  endif()
  if(NOT RA8_ZIG_EXECUTABLE)
    message(FATAL_ERROR "ra8: dfu_bootloader requires zig to compile dfu_dev_key_opt.zig")
  endif()
  set(_dfu_key_dir "${CMAKE_CURRENT_BINARY_DIR}/zig_lib")
  set(_dfu_key_zig "${_dfu_key_dir}/dfu_dev_key_opt.zig")
  set(_dfu_key_obj "${_dfu_key_dir}/dfu_dev_key_opt.zig.o")
  set(_dfu_key_cfg "${_dfu_key_dir}/dev_key_header.txt")
  file(MAKE_DIRECTORY "${_dfu_key_dir}")
  file(WRITE "${_dfu_key_cfg}" "${RA8_DFU_ENC_DEV_KEY_HEADER}")
  list(APPEND _dfu_key_deps "${_dfu_key_cfg}")
  _ra8_zig_target_for_toolchain(_dfu_zig_target _dfu_zig_cpu)
  add_custom_command(
    OUTPUT "${_dfu_key_zig}"
    COMMAND ${Python3_EXECUTABLE} "${CMAKE_CURRENT_SOURCE_DIR}/cmake/gen_dev_key_zig.py" --header
            "${RA8_DFU_ENC_DEV_KEY_HEADER}" --out "${_dfu_key_zig}"
    DEPENDS ${_dfu_key_deps}
    COMMENT "Generating dfu_dev_key_opt.zig"
    VERBATIM
  )
  add_custom_command(
    OUTPUT "${_dfu_key_obj}"
    COMMAND
      ${CMAKE_COMMAND} -E env "${RA8_ZIG_EXECUTABLE}" build-obj -target ${_dfu_zig_target} -mcpu
      ${_dfu_zig_cpu} -O ${RA8_ZIG_OPTIMIZE} -fno-unwind-tables -fno-compiler-rt "${_dfu_key_zig}"
      --cache-dir "${CMAKE_CURRENT_BINARY_DIR}/zig/.cache" "-femit-bin=${_dfu_key_obj}"
    DEPENDS "${_dfu_key_zig}"
    COMMENT "Building Zig opt-in dev key object for ${_dfu_zig_target} ${_dfu_zig_cpu}"
    VERBATIM
  )
  target_sources(dfu_bootloader.elf PRIVATE "${_dfu_key_obj}")
  set_source_files_properties("${_dfu_key_obj}" PROPERTIES EXTERNAL_OBJECT TRUE GENERATED TRUE)
endif()

# The tf-psa include directories are SYSTEM, so its header diagnostics do not
# weaken the full project warning profile on the first-party app and RNG shim.
