# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

set working-directory := ".."

default:
    @echo "TESTS::LOCAL - Native host test runner"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just tests::local::run <name|suite|all>  Run a test, suite, or substring filter natively"
    @echo ""

run name="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "{{ name }}" ]; then
        echo "Error: Please specify a test name, suite, or substring (or 'all')." >&2
        echo "Usage: just tests::local::run <name|suite|all>" >&2
        exit 2
    fi

    SELECTOR="{{ name }}"

    # Allow users to pass namespaced targets (e.g. hal::test_ra8_adc) by stripping the prefix
    SELECTOR="${SELECTOR##*::}"

    if [ "${SELECTOR}" = "zig" ]; then
        "{{ just_executable() }}" zig::test
        exit $?
    elif [ "${SELECTOR}" = "test_unarch_xz" ]; then
        "{{ just_executable() }}" zig::test_codecs
        exit $?
    elif [ "${SELECTOR}" = "ra8_ipif" ] || [ "${SELECTOR}" = "tcpip-host" ]; then
        "{{ just_executable() }}" zig::tcpip-host
        exit $?
    fi

    if [ "${SELECTOR}" = "shared" ]; then
        echo "==> Delegating to apps::shared::test all"
        "{{ just_executable() }}" apps::shared::test all
        exit $?
    elif [ "${SELECTOR}" = "host" ]; then
        echo "==> Delegating to apps::test::run all"
        "{{ just_executable() }}" apps::test::run all
        exit $?
    fi

    if [ "${SELECTOR}" = "all" ] || [ "{{ name }}" = "all" ]; then
        "${RA8_ZIG:-zig}" build host-tests
        exit $?
    fi

    case "${SELECTOR}" in
        hal | storage | usb | wireless | security | net | core | graphics | misc | mocks | if | crypto | npu)
            (cd tests && "${RA8_ZIG:-zig}" build test -Dsuite="${SELECTOR}")
            exit $?
            ;;
    esac

    (cd tests && "${RA8_ZIG:-zig}" build test -Dfilter="${SELECTOR}")
