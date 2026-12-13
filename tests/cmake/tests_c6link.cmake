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
set(RA8_C6LINK_TEST_SUPPORT "")
set(RA8_C6LINK_TEST_MODEL "")

# test_ra8_c6link_wire: the pure layers (decode arena, payload header, TLV
# envelope) on their own, so a failure in the facade test is unambiguous about
# which layer broke. No model, no transport.
add_executable(
  test_ra8_c6link_wire ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_c6link_wire.c
                       ${RA8_C6LINK_SOURCES} $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_ra8_c6link_wire PROPERTIES LINKER_LANGUAGE CXX)
target_compile_options(test_ra8_c6link_wire PRIVATE -Wall -Wextra)
target_include_directories(test_ra8_c6link_wire PRIVATE ${RA8_C6LINK_INCLUDE_DIRS})
add_test(NAME test_ra8_c6link_wire COMMAND test_ra8_c6link_wire)

# test_ra8_c6link: the whole facade against tests/mocks/src/ra8_c6_model.c, which
# decodes what the host transmits with the same generated codec the ESP32-C6
# runs and synthesises the answer the co-processor would send.
add_executable(
  test_ra8_c6link
  ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_c6link.c
  ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_c6link_session.c
  ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_c6link_transport.c
  ${RA8_C6LINK_TEST_SUPPORT}
  ${RA8_C6LINK_TEST_MODEL}
  ${RA8_C6LINK_SOURCES}
  $<TARGET_OBJECTS:ra8_core_hal>
)
set_target_properties(test_ra8_c6link PROPERTIES LINKER_LANGUAGE CXX)
target_compile_options(test_ra8_c6link PRIVATE -Wall -Wextra)
target_include_directories(
  test_ra8_c6link PRIVATE ${RA8_C6LINK_INCLUDE_DIRS} ${CMAKE_CURRENT_SOURCE_DIR}/wireless/inc
)
target_link_libraries(test_ra8_c6link PRIVATE ra8_zig::ra8_support_c6link_model ra8_zig::ra8_c6_model)
add_test(NAME test_ra8_c6link COMMAND test_ra8_c6link)

# test_ra8_ble_c6link: end-to-end BLE HCI transport binding connecting `ra8_ble`
# (libs/ra8_hal) through `port/nimble/src/ble_hci_c6link.c` onto `ra8_c6link`
# against the bounded C6 model.
add_executable(
  test_ra8_ble_c6link
  ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_ra8_ble_c6link.c
  ${RA8_C6LINK_TEST_SUPPORT}
  ${RA8_C6LINK_TEST_MODEL}
  ${RA8_C6LINK_SOURCES}
  $<TARGET_OBJECTS:ra8_core_hal>
)
target_link_libraries(test_ra8_ble_c6link PRIVATE ra8_zig::ra8_nimble_c6link)
set_target_properties(test_ra8_ble_c6link PROPERTIES LINKER_LANGUAGE CXX)
target_compile_options(test_ra8_ble_c6link PRIVATE -Wall -Wextra)
target_include_directories(
  test_ra8_ble_c6link
  PRIVATE ${RA8_C6LINK_INCLUDE_DIRS}
          ${FW_ROOT}/soc/ra8/inc
          ${FW_ROOT}/libs/ra8_hal/inc
          ${FW_ROOT}/libs/ra8_hal/src
          ${FW_ROOT}/port/nimble/inc
)
target_link_libraries(test_ra8_ble_c6link PRIVATE ra8_zig::ra8_support_c6link_model ra8_zig::ra8_c6_model)
add_test(NAME test_ra8_ble_c6link COMMAND test_ra8_ble_c6link)

# test_app_c6_ble_hci: host integration tests for examples/ek_ra8d2/hw_validated/c6/c6_ble_hci
# driving c6_ble_core.c -> ble_hci_c6link -> ra8_ble -> ra8_c6link over the C6 model.
_ra8_test_zig_object(
  ${FW_ROOT}/examples/ek_ra8d2/hw_validated/c6/c6_ble_hci/src/c6_ble_core.zig _c6_ble_core_obj
)
add_executable(
  test_app_c6_ble_hci
  ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_app_c6_ble_hci.c
  ${_c6_ble_core_obj}
  ${RA8_C6LINK_TEST_SUPPORT}
  ${RA8_C6LINK_TEST_MODEL}
  ${RA8_C6LINK_SOURCES}
  $<TARGET_OBJECTS:ra8_core_hal>
)
target_link_libraries(test_app_c6_ble_hci PRIVATE ra8_zig::ra8_nimble_c6link)
set_target_properties(test_app_c6_ble_hci PROPERTIES LINKER_LANGUAGE CXX)
target_compile_options(test_app_c6_ble_hci PRIVATE -Wall -Wextra)
target_include_directories(
  test_app_c6_ble_hci
  PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_validated/c6/c6_ble_hci/inc
          ${RA8_C6LINK_INCLUDE_DIRS}
          ${FW_ROOT}/soc/ra8/inc
          ${FW_ROOT}/libs/ra8_hal/inc
          ${FW_ROOT}/libs/ra8_hal/src
          ${FW_ROOT}/port/nimble/inc
)
target_link_libraries(test_app_c6_ble_hci PRIVATE ra8_zig::ra8_support_c6link_model ra8_zig::ra8_c6_model)
add_test(NAME test_app_c6_ble_hci COMMAND test_app_c6_ble_hci)

# test_app_c6_ble_nimble: host integration tests for examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble
# driving the compiled Apache NimBLE 1.10.0 host + services + transport -> ble_hci_ra8_ble
# -> ra8_ble -> ble_hci_c6link -> ra8_c6link against ra8_c6_model.
ra8_zig_package_dir(nimble RA8_NIMBLE_HOST_DIR)
if(EXISTS "${RA8_NIMBLE_HOST_DIR}/nimble/host/include/host/ble_hs.h")
  file(GLOB RA8_NIMBLE_TEST_HOST_SRCS CONFIGURE_DEPENDS
       "${RA8_NIMBLE_HOST_DIR}/nimble/host/src/*.c"
  )
  list(
    FILTER
    RA8_NIMBLE_TEST_HOST_SRCS
    EXCLUDE
    REGEX
    ".*/ble_gatts_lcl\\.c$"
  )
  add_library(
    nimble_host_test_objs OBJECT
    ${RA8_NIMBLE_TEST_HOST_SRCS}
    ${RA8_NIMBLE_HOST_DIR}/nimble/host/util/src/addr.c
    ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/bas/src/ble_svc_bas.c
    ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/dis/src/ble_svc_dis.c
    ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/gap/src/ble_svc_gap.c
    ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/gatt/src/ble_svc_gatt.c
    ${RA8_NIMBLE_HOST_DIR}/nimble/host/store/config/src/ble_store_config.c
    ${RA8_NIMBLE_HOST_DIR}/nimble/host/store/config/src/ble_store_config_conf.c
    ${RA8_NIMBLE_HOST_DIR}/nimble/transport/src/monitor.c
    ${RA8_NIMBLE_HOST_DIR}/nimble/transport/src/transport.c
    ${RA8_NIMBLE_HOST_DIR}/porting/nimble/src/endian.c
    ${RA8_NIMBLE_HOST_DIR}/porting/nimble/src/mem.c
    ${RA8_NIMBLE_HOST_DIR}/porting/nimble/src/nimble_port.c
    ${RA8_NIMBLE_HOST_DIR}/porting/nimble/src/os_mbuf.c
    ${RA8_NIMBLE_HOST_DIR}/porting/nimble/src/os_mempool.c
    ${RA8_NIMBLE_HOST_DIR}/porting/nimble/src/os_msys.c
  )
  target_include_directories(
    nimble_host_test_objs SYSTEM
    PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/wireless/inc/nimble_host
           ${FW_ROOT}/port/nimble/inc
           ${RA8_NIMBLE_HOST_DIR}/nimble/include
           ${RA8_NIMBLE_HOST_DIR}/nimble/host/include
           ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/bas/include
           ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/dis/include
           ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/gap/include
           ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/gatt/include
           ${RA8_NIMBLE_HOST_DIR}/nimble/host/store/config/include
           ${RA8_NIMBLE_HOST_DIR}/nimble/host/util/include
           ${RA8_NIMBLE_HOST_DIR}/nimble/transport/include
           ${RA8_NIMBLE_HOST_DIR}/porting/nimble/include
    PRIVATE ${RA8_NIMBLE_HOST_DIR}/nimble/host/src
            ${RA8_NIMBLE_HOST_DIR}/nimble/host/store/config/src
  )
  target_compile_options(
    nimble_host_test_objs PRIVATE -w -include${FW_ROOT}/port/nimble/inc/nimble_port_alloc.h
  )

  ra8_add_zig_library(
    NAME
    ra8_nimble_host_port
    ZIG_ROOT
    ${FW_ROOT}/port/nimble
    LIBRARY_NAME
    ra8_nimble_host_port
    ZIG_OPTIONS
    -Dwith-host-port=true
    -Dnimble-root=${RA8_NIMBLE_HOST_DIR}
  )

  _ra8_test_zig_object(
    ${FW_ROOT}/examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble/src/c6_ble_nimble_core.zig
    _c6_ble_nimble_core_obj
  )
  add_executable(
    test_app_c6_ble_nimble
    ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/test_app_c6_ble_nimble.c
    ${CMAKE_CURRENT_SOURCE_DIR}/wireless/src/nimble_npl_host.c
    ${_c6_ble_nimble_core_obj}
    ${RA8_C6LINK_TEST_SUPPORT}
    ${RA8_C6LINK_TEST_MODEL}
    ${RA8_C6LINK_SOURCES}
    $<TARGET_OBJECTS:nimble_host_test_objs>
    $<TARGET_OBJECTS:ra8_core_hal>
  )
  target_link_libraries(
    test_app_c6_ble_nimble PRIVATE ra8_zig::ra8_nimble_host_port ra8_zig::ra8_nimble_c6link
  )
  set_target_properties(test_app_c6_ble_nimble PROPERTIES LINKER_LANGUAGE CXX)
  target_compile_options(test_app_c6_ble_nimble PRIVATE -Wall -Wextra)
  target_include_directories(
    test_app_c6_ble_nimble
    PRIVATE ${FW_ROOT}/examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble/inc
            ${RA8_C6LINK_INCLUDE_DIRS}
            ${FW_ROOT}/soc/ra8/inc
            ${FW_ROOT}/libs/ra8_hal/inc
            ${FW_ROOT}/libs/ra8_hal/src
            ${CMAKE_CURRENT_SOURCE_DIR}/wireless/inc/nimble_host
            ${FW_ROOT}/port/nimble/inc
            ${RA8_NIMBLE_HOST_DIR}/nimble/include
            ${RA8_NIMBLE_HOST_DIR}/nimble/host/include
            ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/bas/include
            ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/dis/include
            ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/gap/include
            ${RA8_NIMBLE_HOST_DIR}/nimble/host/services/gatt/include
            ${RA8_NIMBLE_HOST_DIR}/nimble/host/store/config/include
            ${RA8_NIMBLE_HOST_DIR}/nimble/host/util/include
            ${RA8_NIMBLE_HOST_DIR}/nimble/transport/include
            ${RA8_NIMBLE_HOST_DIR}/porting/nimble/include
  )
  target_link_libraries(test_app_c6_ble_nimble PRIVATE ra8_zig::ra8_support_c6link_model ra8_zig::ra8_c6_model)
add_test(NAME test_app_c6_ble_nimble COMMAND test_app_c6_ble_nimble)
endif()
