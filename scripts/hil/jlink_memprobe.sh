#!/bin/bash -p
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# HIL flash/verify and RAM symbol counter probe delegating to `ra8_emulator hil memprobe`.
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: jlink_memprobe.sh --hex <path> --symbol <name> [options]
  --hex <path>                  Firmware .elf (or .hex/.srec with sibling .elf)
  --symbol <name>               RAM counter symbol name to poll
  --min-advance <N>             Minimum expected u32 advance (default: 5)
  --seconds <S>                 Observation window in seconds (default: 3)
  --app-name <name>             Optional app name used for board inference
  --failure-symbol <name>       Optional failure counter symbol name
  --max-failure-advance <N>     Maximum allowed failure advance (default: 0)
  --board <id>                  Override board ID (ek-ra8d2, fpb-ra8e1, fpb-ra4t1)
  --serial <sn>                 Override J-Link USB serial number
  -h, --help                    Show this help message
EOF
}

hex_path=""
symbol=""
min_advance="5"
seconds="3"
app_name=""
failure_symbol=""
max_failure_advance="0"
board="${RA8_HIL_BOARD:-}"
serial="${RA8_HIL_SERIAL:-}"

while [ "$#" -gt 0 ]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        --hex)
            hex_path="${2:-}"
            shift 2
            ;;
        --symbol)
            symbol="${2:-}"
            shift 2
            ;;
        --min-advance)
            min_advance="${2:-}"
            shift 2
            ;;
        --seconds)
            seconds="${2:-}"
            shift 2
            ;;
        --app-name)
            app_name="${2:-}"
            shift 2
            ;;
        --failure-symbol)
            failure_symbol="${2:-}"
            shift 2
            ;;
        --max-failure-advance)
            max_failure_advance="${2:-}"
            shift 2
            ;;
        --board)
            board="${2:-}"
            shift 2
            ;;
        --serial)
            serial="${2:-}"
            shift 2
            ;;
        *)
            echo "jlink_memprobe.sh: unknown argument: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if [ -z "$hex_path" ] || [ -z "$symbol" ]; then
    echo "jlink_memprobe.sh: --hex and --symbol are required" >&2
    usage >&2
    exit 2
fi

resolve_elf() {
    local input="$1"
    if [ -f "$input" ] && [[ "$input" == *.elf ]]; then
        printf '%s\n' "$input"
        return 0
    fi
    local stem="${input%.*}"
    if [ -f "${stem}.elf" ]; then
        printf '%s\n' "${stem}.elf"
        return 0
    fi
    echo "jlink_memprobe.sh: ELF image not found for $input" >&2
    return 1
}

elf_path="$(resolve_elf "$hex_path")"

if [ -z "$board" ]; then
    hint="${app_name} ${hex_path} ${symbol}"
    case "$hint" in
        *fpb_ra8e1*|*fpb-ra8e1*) board="fpb-ra8e1" ;;
        *fpb_ra4t1*|*fpb-ra4t1*) board="fpb-ra4t1" ;;
        *) board="ek-ra8d2" ;;
    esac
fi

if [ -z "$serial" ]; then
    case "$board" in
        ek-ra8d2) serial="001086567198" ;;
        fpb-ra8e1) serial="001083322193" ;;
        fpb-ra4t1) serial="001088957027" ;;
        *)
            echo "jlink_memprobe.sh: unknown board '$board' (specify --serial)" >&2
            exit 2
            ;;
    esac
fi

emu_bin="${RA8_EMULATOR_BIN:-/usr/local/bin/ra8_emulator}"
pi_host="${PI_HOST:-star}"

build_args() {
    local target_elf="$1"
    args=(
        hil memprobe
        --board "$board"
        --serial "$serial"
        --elf "$target_elf"
        --symbol "$symbol"
        --min-advance "$min_advance"
        --seconds "$seconds"
    )
    if [ -n "$failure_symbol" ]; then
        args+=(--failure-symbol "$failure_symbol" --max-failure-advance "$max_failure_advance")
    fi
}

run_local_probe() {
    local target_elf="$1"
    build_args "$target_elf"
    if id -nG 2>/dev/null | grep -qw "ra8-probe" || [ "$(id -u)" -eq 0 ]; then
        "$emu_bin" "${args[@]}"
    elif sudo -n true >/dev/null 2>&1; then
        sudo -n "$emu_bin" "${args[@]}"
    else
        "$emu_bin" "${args[@]}"
    fi
}

is_local_pi=0
if [ "${RA8_HIL_LOCAL:-0}" = "1" ] || { [ -x "$emu_bin" ] && command -v JLinkExe >/dev/null 2>&1 && [ -d /etc/ra8-ci ]; }; then
    is_local_pi=1
fi

if [ "$is_local_pi" -eq 1 ]; then
    run_local_probe "$elf_path"
    exit 0
fi

remote_elf="/tmp/ra8-hil-$$-${RANDOM}.elf"
cleanup() {
    ssh -n "$pi_host" "rm -f '$remote_elf'" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

scp -q "$elf_path" "${pi_host}:${remote_elf}"
build_args "$remote_elf"
quoted_args="$(printf '%q ' "${args[@]}")"
ssh -n "$pi_host" "if id -nG | grep -qw ra8-probe || [ \$(id -u) -eq 0 ]; then '$emu_bin' $quoted_args; elif sudo -n true >/dev/null 2>&1; then sudo -n '$emu_bin' $quoted_args; else '$emu_bin' $quoted_args; fi"
