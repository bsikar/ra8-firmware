# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#

set working-directory := ".."

default:
    @echo "TESTS - Host Unit & Integration Tests"
    @echo ""
    @echo "SUBMODULES:"
    @echo "  just tests::local          Explore native test commands"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just tests::build          Build the test suite"
    @echo "  just tests::zig            Run the root Zig build-graph test suites"
    @echo "  just tests::clean          Clean the test suite build directory"
    @echo "  just tests::ci_scripts     Run CI/HIL configuration and script self-tests"

    @echo ""
    @echo "CATEGORIES:"
    @echo "  just tests::hal            Hardware Abstraction Layer (HAL) drivers"
    @echo "  just tests::storage        Storage, Filesystem (FS), and Flash Translation Layer (FTL)"
    @echo "  just tests::usb            USB Device, Host, and Class drivers (CDC, MSC, HID)"
    @echo "  just tests::wireless       ESP32-C6 Wi-Fi, BLE, and Modem abstraction"
    @echo "  just tests::security       Security, Crypto, RSIP, and Key Vault"
    @echo "  just tests::net            Networking, LwIP, and Ethernet"
    @echo "  just tests::alphabet_soup  Run the alphabet-soup test lane"
    @echo ""
    @echo "  just tests::shared         App-Level Shared Libraries (Portable)"
    @echo "  just tests::host           Standalone Desktop Applications"
    @echo "  just tests::board          On-Target Standalone Board Applications"
    @echo "  just tests::tools          Desktop Developer Tools and Codecs"

build:
    #!/usr/bin/env bash
    set -euo pipefail
    if grep -q 'b\.step("host-tests"' build.zig; then
        "${RA8_ZIG:-zig}" build host-tests
    else
        bash tests/build_tests.sh
    fi

# Run the root Zig build-graph test suites
zig:
    "{{ just_executable() }}" zig::test

clean:
    rm -rf tests/build*

# Run CI configuration, affected-test, and HIL harness self-tests
ci_scripts:
    python3 ci/test_ci_config.py
    python3 scripts/checks/check_elf_parity.py --selftest
    python3 scripts/checks/check_cmake_freeze.py --selftest
    python3 scripts/hil/hil_lane_guard.py validate
    python3 scripts/hil/test_hil_lane_guard.py
    python3 scripts/ci/test_main_build_partition.py
    python3 scripts/ci/test_select_affected.py
    python3 scripts/checks/test_language_ledger.py
    /bin/bash -p scripts/hil/c6_coprocessor_probe.sh --selftest
    /bin/bash -p scripts/hil/test_run_hil_suite.sh
    /bin/bash -p scripts/hil/test_hil_lanes_runner.sh
    /bin/bash -p scripts/hil/artifact_store.sh --selftest

mod local 'test_local.just'

# --- Category Listings ---

hal:
    bash scripts/builders/list_tests.sh hal

storage:
    bash scripts/builders/list_tests.sh storage

usb:
    bash scripts/builders/list_tests.sh usb

wireless:
    bash scripts/builders/list_tests.sh wireless

security:
    bash scripts/builders/list_tests.sh security

net:
    bash scripts/builders/list_tests.sh net

# --- Host App Tests ---

# Build and run alphabet_soup unit tests
alphabet_soup:
    (cd apps/host/alphabet_soup && "${RA8_ZIG:-zig}" build test)

shared:
    bash scripts/builders/list_tests.sh shared

host:
    bash scripts/builders/list_tests.sh host

board:
    bash scripts/builders/list_tests.sh board

tools:
    bash scripts/builders/list_tests.sh tools
