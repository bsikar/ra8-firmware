# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

set working-directory := ".."

default:
    @echo "TESTS::LOCAL - Native host test runner"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just tests::local::run <name|all>  Run a test or selector natively"
    @echo ""

run name="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "{{ name }}" ]; then
        echo "Error: Please specify a test name or regex (or 'all')." >&2
        echo "Usage: just tests::local::run <name|all>" >&2
        exit 2
    fi

    REGEX="{{ name }}"

    # Allow users to pass namespaced targets (e.g. hal::test_ra8_adc) by stripping the prefix
    REGEX="${REGEX##*::}"

    if [ "${REGEX}" = "zig" ]; then
        "{{ just_executable() }}" zig::test
        exit $?
    elif [ "${REGEX}" = "test_unarch_xz" ]; then
        "{{ just_executable() }}" zig::test_soup
        exit $?
    elif [ "${REGEX}" = "test_abi_fixture" ]; then
        "{{ just_executable() }}" zig::abi
        exit $?
    elif [ "${REGEX}" = "ra8_ipif" ] || [ "${REGEX}" = "netxduo-host" ]; then
        "{{ just_executable() }}" zig::netxduo-host
        exit $?
    fi

    # Dispatch suites owned by the root Zig build graph directly without invoking CMake.
    if python3 - "${REGEX}" <<'PY_ZIG_SUITE'
    import pathlib, re, sys

    wanted = sys.argv[1]
    text = pathlib.Path("build.zig").read_text(encoding="utf-8")
    for m in re.finditer(r'\.c_suite_path\s*=\s*"([^"]+)"', text):
        if pathlib.Path(m.group(1)).stem == wanted:
            raise SystemExit(0)
    raise SystemExit(1)
    PY_ZIG_SUITE
    then
        "${RA8_ZIG:-zig}" build test-c -Dsuite="${REGEX}"
        exit $?
    fi

    if [ "${REGEX}" = "shared" ]; then
        echo "==> Delegating to apps::shared::test all"
        "{{ just_executable() }}" apps::shared::test all
        exit $?
    elif [ "${REGEX}" = "host" ]; then
        echo "==> Delegating to apps::test::run all"
        "{{ just_executable() }}" apps::test::run all
        exit $?
    fi

    "{{ just_executable() }}" tests::build

    if [ "${REGEX}" = "all" ] || [ "{{ name }}" = "all" ]; then
        bash tests/run_tests.sh
        exit $?
    elif [ "${REGEX}" = "hal" ]; then
        REGEX="test_ra8_(adc|dac|gpt|i2c|i3c|spi|sci|can|ether|usb_dcd|usb_hcd|sdhi|xspi|mipi|glcdc|pdg|pcntr|iwdt|wdt|lpm|rtc|cgc|fcu|gpio|icu|ipc|isr|mstp|pdm|poeg|pwr|reset|scb|systick|time|timer)"
    elif [ "${REGEX}" = "storage" ]; then
        REGEX="test_ra8_(fs|ftl|io_blockdev|io_vfs|sdmmc|sdcard|sram)"
    elif [ "${REGEX}" = "usb" ]; then
        REGEX="test_ra8_usb"
    elif [ "${REGEX}" = "wireless" ]; then
        REGEX="test_ra8_(wifi|modem|tls)"
    elif [ "${REGEX}" = "security" ]; then
        REGEX="test_ra8_(rsip|psa|secure|tz|key|pin|rot|root_of_trust)"
    elif [ "${REGEX}" = "net" ]; then
        REGEX="test_ra8_(net|layer3|nsc|rmac|tls_net)"
    fi

    bash tests/run_tests.sh -R "$REGEX"
