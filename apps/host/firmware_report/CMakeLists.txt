# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

cmake_minimum_required(VERSION 3.20)
project(firmware_report NONE)

enable_testing()

find_program(ZIG_EXECUTABLE NAMES zig REQUIRED)
find_program(NM_EXECUTABLE NAMES llvm-nm nm REQUIRED)

set(FIRMWARE_REPORT_ZIG_PREFIX ${CMAKE_CURRENT_BINARY_DIR}/zig-out)
if(WIN32)
  set(FIRMWARE_REPORT_ZIG_LIBRARY ${FIRMWARE_REPORT_ZIG_PREFIX}/lib/firmware_report_provider.lib)
  set(FIRMWARE_REPORT_EXECUTABLE ${FIRMWARE_REPORT_ZIG_PREFIX}/bin/firmware_report.exe)
else()
  set(FIRMWARE_REPORT_ZIG_LIBRARY
      ${FIRMWARE_REPORT_ZIG_PREFIX}/lib/libfirmware_report_provider.a
  )
  set(FIRMWARE_REPORT_EXECUTABLE ${FIRMWARE_REPORT_ZIG_PREFIX}/bin/firmware_report)
endif()

add_custom_target(
  firmware_report_zig ALL
  COMMAND ${ZIG_EXECUTABLE} build --prefix ${FIRMWARE_REPORT_ZIG_PREFIX}
  COMMAND ${CMAKE_COMMAND} -E copy_if_different ${FIRMWARE_REPORT_EXECUTABLE}
          ${CMAKE_CURRENT_BINARY_DIR}/firmware_report${CMAKE_EXECUTABLE_SUFFIX}
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
  BYPRODUCTS ${FIRMWARE_REPORT_ZIG_LIBRARY} ${FIRMWARE_REPORT_EXECUTABLE}
             ${CMAKE_CURRENT_BINARY_DIR}/firmware_report${CMAKE_EXECUTABLE_SUFFIX}
  COMMENT "Building pure Zig firmware_report provider and CLI"
  VERBATIM
)

add_test(
  NAME test_firmware_report_zig
  COMMAND ${ZIG_EXECUTABLE} build test
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
)
add_test(
  NAME test_firmware_report_symbols
  COMMAND
    ${CMAKE_COMMAND} -DNM=${NM_EXECUTABLE} -DLIBRARY=${FIRMWARE_REPORT_ZIG_LIBRARY}
    -DHEADER=${CMAKE_CURRENT_SOURCE_DIR}/inc/firmware_report.h
    -DZIG_SOURCE=${CMAKE_CURRENT_SOURCE_DIR}/zig/src/abi.zig -P
    ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_symbols.cmake
)
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/negative_abi_header.h
     "firmware_report_status_t firmware_report_create(void);\n"
     "firmware_report_status_t firmware_report_release(void);\n"
)
add_test(
  NAME test_firmware_report_symbols_selftest
  COMMAND
    ${CMAKE_COMMAND} -DNM=${NM_EXECUTABLE} -DLIBRARY=${FIRMWARE_REPORT_ZIG_LIBRARY}
    -DHEADER=${CMAKE_CURRENT_BINARY_DIR}/negative_abi_header.h
    -DZIG_SOURCE=${CMAKE_CURRENT_SOURCE_DIR}/zig/src/abi.zig -P
    ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_symbols.cmake
)
set_tests_properties(test_firmware_report_symbols_selftest PROPERTIES WILL_FAIL TRUE)

file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/cli_fixture.bin "hello")
add_test(
  NAME test_firmware_report_command
  COMMAND
    ${CMAKE_COMMAND} -DEXECUTABLE=${FIRMWARE_REPORT_EXECUTABLE}
    -DFIXTURE=${CMAKE_CURRENT_BINARY_DIR}/cli_fixture.bin -P
    ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_cli.cmake
)

add_test(NAME test_firmware_report_inventory_selftest
         COMMAND ${CMAKE_COMMAND} -DACTUAL_TESTS=test_firmware_report_zig -P
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_test_inventory.cmake
)
set_tests_properties(test_firmware_report_inventory_selftest PROPERTIES WILL_FAIL TRUE)

set(FIRMWARE_REPORT_REQUIRED_TESTS
    test_firmware_report_command
    test_firmware_report_inventory_selftest
    test_firmware_report_symbols
    test_firmware_report_symbols_selftest
    test_firmware_report_zig
)
get_property(
  FIRMWARE_REPORT_REGISTERED_TESTS
  DIRECTORY
  PROPERTY TESTS
)
list(SORT FIRMWARE_REPORT_REQUIRED_TESTS)
list(SORT FIRMWARE_REPORT_REGISTERED_TESTS)
if(NOT "${FIRMWARE_REPORT_REGISTERED_TESTS}" STREQUAL "${FIRMWARE_REPORT_REQUIRED_TESTS}")
  message(FATAL_ERROR "firmware_report CTest inventory ${FIRMWARE_REPORT_REGISTERED_TESTS}; "
                      "required ${FIRMWARE_REPORT_REQUIRED_TESTS}"
  )
endif()
