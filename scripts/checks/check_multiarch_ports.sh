#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Multi-arch portability & cross-compile smoke check (RA8FW-1832).
#
# Usage:
#   bash scripts/checks/check_multiarch_ports.sh [--require-qemu]
#
# Verifies:
#   1. Portability audit gate (`scripts/checks/check_portability_gate.py`)
#   2. Zig formatting (`zig fmt --check`) for non-Renesas board packages
#   3. File-size / inline-test policy (`scripts/checks/check_file_size.py`)
#   4. Host unit tests (`zig build test -j1`) for `fw_board_rp2350` & `fw_board_rv32_virt`
#   5. Cross-compilation of freestanding bootable ELFs:
#        - `libs/boards/fw_board_rp2350`    -> `thumb-freestanding-eabihf` (`cortex_m33`)
#        - `libs/boards/fw_board_rv32_virt` -> `riscv32-freestanding-none` (`generic_rv32+m+c`)
#   6. ELF32 machine/class/entry/boot-metadata validation via Python:
#        - RP2350: ARM32 Thumb entry in XIP flash + Picobin `IMAGE_DEF` block
#        - RV32IMC: RISC-V `EF_RISCV_RVC` + `0x80000000` entry + boot banner string
#   7. QEMU `qemu-system-riscv32` boot smoke test (fails if `--require-qemu`
#      is passed and QEMU is missing; skips honestly otherwise)
#
# NOTE (RA8FW-1832): `.github/workflows/*` wiring for this script is deferred
# until a workflow-scoped GitHub token is available to update workflow YAML.

set -euo pipefail

REQUIRE_QEMU=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --require-qemu)
            REQUIRE_QEMU=1
            shift
            ;;
        -h|--help)
            echo "usage: $0 [--require-qemu]"
            exit 0
            ;;
        *)
            echo "ERROR: unknown argument: $1" >&2
            echo "usage: $0 [--require-qemu]" >&2
            exit 2
            ;;
    esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

if [[ -n "${ZIG:-}" ]]; then
    ZIG_BIN="${ZIG}"
elif command -v zig >/dev/null 2>&1; then
    ZIG_BIN="$(command -v zig)"
elif [[ -x "${HOME}/opt/zig-0.17.0/zig" ]]; then
    ZIG_BIN="${HOME}/opt/zig-0.17.0/zig"
else
    echo "ERROR: zig toolchain not found in PATH or ${HOME}/opt/zig-0.17.0/zig" >&2
    exit 1
fi

PYTHON_BIN="${PYTHON:-python3}"
if ! command -v "${PYTHON_BIN}" >/dev/null 2>&1; then
    echo "ERROR: python3 not found" >&2
    exit 1
fi

echo "=== [1/7] Portability gate selftest & repo check ==="
"${PYTHON_BIN}" "${REPO_ROOT}/scripts/checks/check_portability_gate.py" --selftest
"${PYTHON_BIN}" "${REPO_ROOT}/scripts/checks/check_portability_gate.py"

echo "=== [2/7] Zig fmt check ==="
"${ZIG_BIN}" fmt --check \
    "${REPO_ROOT}/libs/boards/fw_board_rp2350" \
    "${REPO_ROOT}/libs/boards/fw_board_rv32_virt"

echo "=== [3/7] File-size & first-test-block policy check ==="
"${PYTHON_BIN}" "${REPO_ROOT}/scripts/checks/check_file_size.py" \
    "${REPO_ROOT}/libs/boards/fw_board_rp2350" \
    "${REPO_ROOT}/libs/boards/fw_board_rv32_virt" \
    "${REPO_ROOT}/scripts/checks/check_portability_gate.py" \
    "${REPO_ROOT}/scripts/checks/check_multiarch_ports.sh"

echo "=== [4/7] RP2350 Cortex-M33 host tests + freestanding ELF ==="
(
    cd "${REPO_ROOT}/libs/boards/fw_board_rp2350"
    "${ZIG_BIN}" build test -j1
    "${ZIG_BIN}" build demo -j1
)

echo "=== [5/7] RISC-V RV32IMC host tests + freestanding ELF ==="
(
    cd "${REPO_ROOT}/libs/boards/fw_board_rv32_virt"
    "${ZIG_BIN}" build test -j1
    "${ZIG_BIN}" build demo -j1
)

echo "=== [6/7] Verify emitted ELF32 machine headers, entry points & boot metadata ==="
"${PYTHON_BIN}" - "${REPO_ROOT}" <<'PYEOF'
import struct
import sys
from pathlib import Path

root = Path(sys.argv[1])
checks = [
    ("libs/boards/fw_board_rp2350/zig-out/bin/rp2350_demo.elf", 40, 0x10000000, 0x10400000, "ARM32 Cortex-M33"),
    ("libs/boards/fw_board_rv32_virt/zig-out/bin/rv32_virt_demo.elf", 243, 0x80000000, 0x81000000, "RISC-V RV32IMC"),
]
for rel, want_machine, lo, hi, label in checks:
    elf = root / rel
    if not elf.is_file():
        raise SystemExit(f"FAIL: missing ELF {rel}")
    raw = elf.read_bytes()
    if len(raw) < 52:
        raise SystemExit(f"FAIL: {rel} truncated ELF header")
    magic = raw[:4]
    ei_class = raw[4]
    ei_data = raw[5]
    e_type, e_machine, _ver, e_entry, _phoff, _shoff, e_flags = struct.unpack_from("<HHIIIII", raw, 16)
    if magic != b"\x7fELF" or ei_class != 1 or ei_data != 1:
        raise SystemExit(f"FAIL: {rel} is not little-endian ELF32")
    if e_type != 2 or e_machine != want_machine:
        raise SystemExit(
            f"FAIL: {rel} unexpected type={e_type} machine={e_machine} (want 2/{want_machine})"
        )
    if not (lo <= e_entry < hi):
        raise SystemExit(
            f"FAIL: {rel} entry 0x{e_entry:08x} outside [0x{lo:08x}, 0x{hi:08x})"
        )
    if want_machine == 40:
        if (e_entry & 1) == 0:
            raise SystemExit(f"FAIL: {rel} Cortex-M33 entry 0x{e_entry:08x} missing Thumb bit")
        picobin_hdr = struct.pack("<II", 0xFFFFDED3, 0x10210142)
        picobin_ftr = struct.pack("<I", 0xAB123579)
        if picobin_hdr not in raw or picobin_ftr not in raw:
            raise SystemExit(f"FAIL: {rel} missing RP2350 Picobin IMAGE_DEF block")
        meta = "Thumb+Picobin IMAGE_DEF OK"
    else:
        if (e_flags & 0x1) == 0:
            raise SystemExit(f"FAIL: {rel} missing EF_RISCV_RVC flag (e_flags=0x{e_flags:08x})")
        if b"fw_board_rv32_virt: RV32IMC M-mode boot OK" not in raw:
            raise SystemExit(f"FAIL: {rel} missing RV32IMC boot banner string")
        meta = f"RVC e_flags=0x{e_flags:08x}+banner OK"
    print(f"  OK {label}: {rel} ({elf.stat().st_size} B, entry=0x{e_entry:08x}, {meta})")
PYEOF

echo "=== [7/7] QEMU RISC-V virt boot smoke test ==="
RV32_ELF="${REPO_ROOT}/libs/boards/fw_board_rv32_virt/zig-out/bin/rv32_virt_demo.elf"
if command -v qemu-system-riscv32 >/dev/null 2>&1; then
    QEMU_OUT="$(timeout 10s qemu-system-riscv32 \
        -machine virt -bios none -nographic \
        -kernel "${RV32_ELF}" 2>&1 || true)"
    echo "${QEMU_OUT}"
    if grep -q "fw_board_rv32_virt: RV32IMC M-mode boot OK" <<<"${QEMU_OUT}"; then
        echo "  OK QEMU qemu-system-riscv32 boot banner observed"
    else
        echo "FAIL: QEMU ran but expected RV32IMC boot banner was not observed" >&2
        exit 1
    fi
elif [[ "${REQUIRE_QEMU}" -eq 1 ]]; then
    echo "FAIL: --require-qemu set but qemu-system-riscv32 is not installed on this host" >&2
    exit 1
else
    echo "  SKIP: qemu-system-riscv32 not installed on this host (ELF cross-compile + host scheduler/trap tests verified)"
fi

echo "check_multiarch_ports.sh: PASS"
