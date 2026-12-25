#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Unit tests for scripts/dev/tty_resolve.sh.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/dev/tty_resolve.sh
. "${SCRIPT_DIR}/tty_resolve.sh"

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

pass=0
assert_eq() {
  local got="$1" want="$2" label="$3"
  if [ "$got" != "$want" ]; then
    echo "FAIL (${label}): got '${got}', want '${want}'" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

# 1. ra8_tty_by_id: unique match, no match, ambiguous, serial hint disambiguation
touch "${TMP_DIR}/usb-SEGGER_J-Link_001086567198-if00"
assert_eq \
  "$(ra8_tty_by_id "${TMP_DIR}/usb-SEGGER_J-Link_*-if00")" \
  "${TMP_DIR}/usb-SEGGER_J-Link_001086567198-if00" \
  "single by-id match"

assert_eq \
  "$(ra8_tty_by_id "${TMP_DIR}/usb-NOPE_*-if00")" \
  "" \
  "no by-id match prints empty"

touch "${TMP_DIR}/usb-SEGGER_J-Link_001083322193-if00"
ambig_err="${TMP_DIR}/ambig.err"
ambig_out="$(ra8_tty_by_id "${TMP_DIR}/usb-SEGGER_J-Link_*-if00" 2>"$ambig_err")"
assert_eq "$ambig_out" "" "ambiguous match prints empty stdout"
grep -q "ambiguous -- 2 devices" "$ambig_err" || {
  echo "FAIL: ambiguous match missing stderr message" >&2
  exit 1
}
pass=$((pass + 1))

assert_eq \
  "$(ra8_tty_by_id "${TMP_DIR}/usb-SEGGER_J-Link_*-if00" "001083322193")" \
  "${TMP_DIR}/usb-SEGGER_J-Link_001083322193-if00" \
  "serial hint disambiguates two probes"

# 2. ra8_tty_resolve: explicit env overrides win immediately
assert_eq \
  "$(RA8_CONSOLE_TTY=/dev/ttyFAKE0 ra8_tty_resolve console)" \
  "/dev/ttyFAKE0" \
  "RA8_CONSOLE_TTY override"

assert_eq \
  "$(C6_CONSOLE_TTY=/dev/ttyFAKE1 ra8_tty_resolve c6)" \
  "/dev/ttyFAKE1" \
  "C6_CONSOLE_TTY override"

# 3. Unknown kind fails with non-zero
rc=0
ra8_tty_resolve bogus >/dev/null 2>&1 || rc=$?
[ "$rc" -ne 0 ] || {
  echo "FAIL: unknown kind should fail" >&2
  exit 1
}
pass=$((pass + 1))

echo "test_tty_resolve.sh: PASS (${pass} assertions)"
