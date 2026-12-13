# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

set(REQUIRED_TESTS
    test_firmware_report_command
    test_firmware_report_inventory_selftest
    test_firmware_report_symbols
    test_firmware_report_symbols_selftest
    test_firmware_report_zig
)
list(SORT REQUIRED_TESTS)
set(ACTUAL_LIST ${ACTUAL_TESTS})
list(SORT ACTUAL_LIST)
if(NOT "${ACTUAL_LIST}" STREQUAL "${REQUIRED_TESTS}")
  message(FATAL_ERROR "firmware_report test inventory mismatch: got ${ACTUAL_LIST}; expected ${REQUIRED_TESTS}")
endif()
