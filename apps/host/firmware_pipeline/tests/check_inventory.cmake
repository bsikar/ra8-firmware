# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

set(REQUIRED_TESTS
    test_firmware_pipeline_inventory_selftest
    test_firmware_pipeline_non_utf8
    test_firmware_pipeline_symbols
    test_firmware_pipeline_symbols_selftest
    test_firmware_pipeline_zig
    test_firmware_pipeline_zig_host
    test_firmware_pipeline_zig_main_command
)
list(SORT REQUIRED_TESTS)
set(ACTUAL_LIST ${ACTUAL_TESTS})
list(SORT ACTUAL_LIST)
if(NOT "${ACTUAL_LIST}" STREQUAL "${REQUIRED_TESTS}")
  message(FATAL_ERROR "firmware_pipeline test inventory mismatch: got ${ACTUAL_LIST}; expected ${REQUIRED_TESTS}")
endif()
