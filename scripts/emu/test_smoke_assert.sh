#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Unit tests for scripts/emu/smoke_assert.sh (pc_in_halt_loop and count_ppm_colors).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

# Stub nm outputting realistic ARM ELF symbols (including zero-size and 3-field lines).
cat <<'EOF' > "${TMP_DIR}/fake_nm"
#!/usr/bin/env bash
cat <<'SYMS'
02000100 00000010 T main
02000200 00000008 T app_panic_halt
02000300 00000000 T HardFault_Handler
02000400 00000014 T ra8_exception_halt_loop
02000500 T sizeless_ignored_symbol
SYMS
EOF
chmod +x "${TMP_DIR}/fake_nm"

# Stub ra8_emu_hil.sh for count_ppm_colors.
mkdir -p "${TMP_DIR}/root/scripts/emu"
cat <<'EOF' > "${TMP_DIR}/root/scripts/emu/ra8_emu_hil.sh"
#!/usr/bin/env bash
if [ "${1:-}" = "ppm-colors" ] && [ "${2:-}" = "--ppm" ] && [ -f "${3:-}" ]; then
  echo "42"
  exit 0
fi
exit 1
EOF
chmod +x "${TMP_DIR}/root/scripts/emu/ra8_emu_hil.sh"

ROOT="${TMP_DIR}/root"
RA8_NM="${TMP_DIR}/fake_nm"
export ROOT RA8_NM

# shellcheck source=scripts/emu/smoke_assert.sh
. "${REPO_ROOT}/scripts/emu/smoke_assert.sh"

pass=0
assert_halt() {
  local pc="$1" label="$2"
  if ! pc_in_halt_loop "/dev/null" "$pc"; then
    echo "FAIL: expected pc_in_halt_loop=true for ${label} (${pc})" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

assert_not_halt() {
  local pc="$1" label="$2"
  if pc_in_halt_loop "/dev/null" "$pc"; then
    echo "FAIL: expected pc_in_halt_loop=false for ${label} (${pc})" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

assert_halt $((0x02000200)) "app_panic_halt start"
assert_halt $((0x02000206)) "app_panic_halt interior"
assert_not_halt $((0x02000208)) "app_panic_halt end (exclusive)"
assert_halt $((0x02000302)) "zero-size HardFault_Handler (4-byte window)"
assert_not_halt $((0x02000304)) "past zero-size HardFault_Handler"
assert_halt $((0x02000410)) "ra8_exception_halt_loop interior"
assert_not_halt $((0x02000104)) "normal main function"
assert_not_halt $((0x02000500)) "3-field sizeless symbol"

touch "${TMP_DIR}/frame.ppm"
got_ok="$(count_ppm_colors "${TMP_DIR}/frame.ppm")"
[ "$got_ok" = "42" ] || {
  echo "FAIL: count_ppm_colors expected 42, got ${got_ok}" >&2
  exit 1
}
pass=$((pass + 1))

got_err="$(count_ppm_colors "${TMP_DIR}/missing.ppm")"
[ "$got_err" = "0" ] || {
  echo "FAIL: count_ppm_colors error fallback expected 0, got ${got_err}" >&2
  exit 1
}
pass=$((pass + 1))

echo "test_smoke_assert.sh: PASS (${pass} assertions)"
