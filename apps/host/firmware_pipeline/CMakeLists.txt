# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

cmake_minimum_required(VERSION 3.20)
project(firmware_pipeline NONE)

enable_testing()

find_program(ZIG_EXECUTABLE NAMES zig REQUIRED)
find_program(NM_EXECUTABLE NAMES llvm-nm nm REQUIRED)

set(PIPELINE_ZIG_DIR ${CMAKE_CURRENT_SOURCE_DIR}/zig)
set(PIPELINE_ZIG_PREFIX ${CMAKE_CURRENT_BINARY_DIR}/zig-out)
if(WIN32)
  message(FATAL_ERROR "firmware_pipeline requires a POSIX host")
endif()
set(PIPELINE_ZIG_LIBRARY ${PIPELINE_ZIG_PREFIX}/lib/libfirmware_pipeline_zig.a)
set(PIPELINE_ZIG_MAIN_EXECUTABLE ${PIPELINE_ZIG_PREFIX}/bin/firmware_pipeline_zig_main)

add_custom_target(
  firmware_pipeline_zig ALL
  COMMAND ${ZIG_EXECUTABLE} build --prefix ${PIPELINE_ZIG_PREFIX}
  COMMAND ${CMAKE_COMMAND} -E copy_if_different ${PIPELINE_ZIG_MAIN_EXECUTABLE}
          ${CMAKE_CURRENT_BINARY_DIR}/firmware_pipeline
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
  BYPRODUCTS ${PIPELINE_ZIG_LIBRARY} ${PIPELINE_ZIG_MAIN_EXECUTABLE}
             ${CMAKE_CURRENT_BINARY_DIR}/firmware_pipeline
  COMMENT "Building pure Zig firmware_pipeline"
  VERBATIM
)

add_test(
  NAME test_firmware_pipeline_zig_host
  COMMAND ${ZIG_EXECUTABLE} build test
  WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
)
add_test(
  NAME test_firmware_pipeline_zig
  COMMAND ${ZIG_EXECUTABLE} build --build-file ${PIPELINE_ZIG_DIR}/build.zig test
)
add_test(
  NAME test_firmware_pipeline_symbols
  COMMAND
    ${CMAKE_COMMAND} -DNM=${NM_EXECUTABLE} -DZIG_LIBRARY=${PIPELINE_ZIG_LIBRARY}
    -DPUBLIC_HEADER=${CMAKE_CURRENT_SOURCE_DIR}/inc/firmware_pipeline.h
    -DZIG_SOURCE=${PIPELINE_ZIG_DIR}/src/adapter.zig -P
    ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_symbols.cmake
)
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/negative_pipeline.h "missing contract\n")
add_test(
  NAME test_firmware_pipeline_symbols_selftest
  COMMAND
    ${CMAKE_COMMAND} -DNM=${NM_EXECUTABLE} -DZIG_LIBRARY=${PIPELINE_ZIG_LIBRARY}
    -DPUBLIC_HEADER=${CMAKE_CURRENT_BINARY_DIR}/negative_pipeline.h
    -DZIG_SOURCE=${PIPELINE_ZIG_DIR}/src/adapter.zig -P
    ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_symbols.cmake
)
set_tests_properties(test_firmware_pipeline_symbols_selftest PROPERTIES WILL_FAIL TRUE)

file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/cli_fixture.bin "hello")
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/empty_fixture.bin "")
add_test(
  NAME test_firmware_pipeline_zig_main_command
  COMMAND
    ${CMAKE_COMMAND} -DEXECUTABLE=${PIPELINE_ZIG_MAIN_EXECUTABLE}
    -DFIXTURE=${CMAKE_CURRENT_BINARY_DIR}/cli_fixture.bin
    -DEMPTY_FIXTURE=${CMAKE_CURRENT_BINARY_DIR}/empty_fixture.bin -P
    ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_cli.cmake
)
add_test(NAME test_firmware_pipeline_non_utf8
         COMMAND /bin/bash ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_non_utf8_parity.sh
                 ${PIPELINE_ZIG_MAIN_EXECUTABLE}
)
add_test(NAME test_firmware_pipeline_inventory_selftest
         COMMAND ${CMAKE_COMMAND} -DACTUAL_TESTS=test_firmware_pipeline_zig -P
                 ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_inventory.cmake
)
set_tests_properties(test_firmware_pipeline_inventory_selftest PROPERTIES WILL_FAIL TRUE)

set(PIPELINE_REQUIRED_TESTS
    test_firmware_pipeline_inventory_selftest
    test_firmware_pipeline_non_utf8
    test_firmware_pipeline_symbols
    test_firmware_pipeline_symbols_selftest
    test_firmware_pipeline_zig
    test_firmware_pipeline_zig_host
    test_firmware_pipeline_zig_main_command
)
get_property(
  PIPELINE_REGISTERED_TESTS
  DIRECTORY
  PROPERTY TESTS
)
list(SORT PIPELINE_REQUIRED_TESTS)
list(SORT PIPELINE_REGISTERED_TESTS)
if(NOT "${PIPELINE_REGISTERED_TESTS}" STREQUAL "${PIPELINE_REQUIRED_TESTS}")
  message(
    FATAL_ERROR
      "firmware_pipeline tests ${PIPELINE_REGISTERED_TESTS}; required ${PIPELINE_REQUIRED_TESTS}"
  )
endif()
