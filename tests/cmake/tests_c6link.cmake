# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# ra8_c6link host tests: the facade over the ported esp-hosted host
# driver, driven against a co-processor model that speaks the real wire format.
#
# These cannot come from the ra8_add_test() auto-glob. ra8_c6link encodes and
# decodes the vendored esp-hosted `Rpc` protobuf message, so it needs the
# generated codec (esp_hosted_rpc.pb-c.c) and the protobuf-c runtime compiled
# alongside it plus four esp-hosted include directories -- none of which
# ra8_core_hal carries, and none of which the rest of the host build wants.
# Same shape as the LevelX-backed cache-store tests in tests_storage.cmake.
#
# ra8_core_hal is still linked in: it supplies ra8_err / ra8_log / ra8_check.
#
# Included from tests/CMakeLists.txt. CMake include() is textual within the
# same directory scope, so every variable and target defined here is visible
# to the driver and to the fragments included after it.

# RA8_ESP_HOSTED_HOST_DIR / RA8_PROTOBUF_C_DIR: pinned packages, resolved in
# core_hal.cmake.
set(RA8_C6LINK_VENDOR_DIR ${RA8_ESP_HOSTED_HOST_DIR})

# The vendored subset ra8_c6link reaches, the generated codec and the runtime
# that walks its descriptors, is no longer compiled per target: the zig
# library machinery attaches it as an object soup beside ra8_zig::ra8_c6link
# (RA8FW-1268), so every consumer gets it and none of these suites compiles a
# second copy.

set(RA8_C6LINK_INCLUDE_DIRS
    ${FW_ROOT}/libs/ra8_c6link/inc
    ${FW_ROOT}/libs/ra8_c6link/src
    ${FW_ROOT}/libs/ra8_core/inc
    ${FW_ROOT}/port/esp-hosted/inc
    # tests/ itself, for unity_minimal.h -- the mock asserts inside the
    # transport rows, so it needs the harness the tests use.
    ${RA8_TEST_SHARED_INCLUDE_DIRS}
    ${CMAKE_CURRENT_SOURCE_DIR}/mocks/inc
    ${CMAKE_CURRENT_SOURCE_DIR}/support/inc
    ${RA8_C6LINK_VENDOR_DIR}/common
    ${RA8_C6LINK_VENDOR_DIR}/common/transport
    ${RA8_C6LINK_VENDOR_DIR}/common/proto
    ${RA8_PROTOBUF_C_DIR}
)

file(GLOB RA8_C6LINK_SOURCES CONFIGURE_DEPENDS ${FW_ROOT}/libs/ra8_c6link/src/*.c)

# The facade suites share one bounded model fixture.
# It owns the decode arena and observation log inside each executable, while its
# internal header exposes only deliberate test operations and observations.
set(RA8_C6LINK_TEST_SUPPORT ${CMAKE_CURRENT_SOURCE_DIR}/support/src/ra8_c6link_model_test.c)
set(RA8_C6LINK_TEST_MODEL ${CMAKE_CURRENT_SOURCE_DIR}/mocks/src/ra8_c6_model.c)

# All C c6link/BLE C6Link suites were ported to Zig in tests/wireless/tests/ (RA8FW-1572).
if(ZIG_EXECUTABLE)
  _ra8_zig_cache_dirs(_ra8_c6_global_cache _ra8_c6_local_cache)
  add_test(
    NAME ra8_suite_c6link_zig_tests
    COMMAND
      "${CMAKE_COMMAND}" -E env "ZIG_GLOBAL_CACHE_DIR=${_ra8_c6_global_cache}"
      "${ZIG_EXECUTABLE}" build test -Dsuite=c6link --cache-dir "${_ra8_c6_local_cache}"
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
  )
  set_tests_properties(ra8_suite_c6link_zig_tests PROPERTIES TIMEOUT 600 RESOURCE_LOCK zig_build_test)
endif()
