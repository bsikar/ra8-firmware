#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# Unit tests for scripts/hil/lib/jlink_common.sh.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/hil/lib/jlink_common.sh
. "${SCRIPT_DIR}/lib/jlink_common.sh"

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

assert_rc() {
  local want="$1" label="$2"
  shift 2
  local rc=0
  "$@" >/dev/null 2>&1 || rc=$?
  if [ "$rc" -ne "$want" ]; then
    echo "FAIL (${label}): got rc=${rc}, want rc=${want}" >&2
    exit 1
  fi
  pass=$((pass + 1))
}

# 1. Board resolution
assert_eq "$(ra8_hil_resolve_board "custom" "ignored")" "custom" "explicit board"
assert_eq "$(ra8_hil_resolve_board "" "examples/fpb_ra8e1/blink")" "fpb-ra8e1" "infer fpb-ra8e1"
assert_eq "$(ra8_hil_resolve_board "" "examples/fpb-ra4t1/blink")" "fpb-ra4t1" "infer fpb-ra4t1"
assert_eq "$(ra8_hil_resolve_board "" "examples/ek_ra8d2/blink")" "ek-ra8d2" "default ek-ra8d2"

# 2. Serial lookup
assert_eq "$(ra8_hil_default_serial "ek-ra8d2" "999999")" "999999" "explicit serial"
assert_eq "$(RA8_HIL_SERIAL_EK_RA8D2="000000000001" ra8_hil_default_serial "ek-ra8d2")" "000000000001" "env ek-ra8d2 serial"
assert_eq "$(RA8_HIL_SERIAL_FPB_RA8E1="000000000002" ra8_hil_default_serial "fpb-ra8e1")" "000000000002" "env fpb-ra8e1 serial"
assert_eq "$(RA8_HIL_SERIAL_FPB_RA4T1="000000000003" ra8_hil_default_serial "fpb-ra4t1")" "000000000003" "env fpb-ra4t1 serial"
assert_eq "$(RA8_HIL_SERIAL="000000000099" ra8_hil_default_serial "ek-ra8d2")" "000000000099" "generic RA8_HIL_SERIAL fallback"
assert_eq "$(RA8_PROBE_SERIAL="000000000077" ra8_hil_default_serial "ek-ra8d2")" "000000000077" "RA8_PROBE_SERIAL fallback"
# shellcheck disable=SC2016  # positional $1 expands inside child bash
assert_rc 2 "unset serial fails closed" env -u RA8_HIL_SERIAL -u RA8_HIL_SERIAL_EK_RA8D2 -u RA8_PROBE_SERIAL -u JLINK_SN bash -c '. "$1"; ra8_hil_default_serial "ek-ra8d2"' _ "${SCRIPT_DIR}/lib/jlink_common.sh"
assert_rc 2 "unknown board serial" ra8_hil_default_serial "bad-board"

# 2b. ra8_probe target and binary resolution
assert_eq "$(ra8_hil_probe_target "ek-ra8d2")" "ra8d2" "ek-ra8d2 probe target"
assert_eq "$(ra8_hil_probe_target "fpb-ra8e1")" "ra8e1" "fpb-ra8e1 probe target"
assert_eq "$(ra8_hil_probe_target "fpb-ra4t1")" "ra4t1" "fpb-ra4t1 probe target"
assert_eq "$(ra8_hil_probe_target "ra8p1")" "ra8p1" "ra8p1 probe target"
assert_rc 2 "unsupported board probe target" ra8_hil_probe_target "bad-board"

cat <<'EOF' >"${TMP_DIR}/fake_probe"
#!/usr/bin/env bash
echo "PROBE_ARGS:$*"
exit "${FAKE_PROBE_RC:-0}"
EOF
chmod +x "${TMP_DIR}/fake_probe"
assert_eq "$(RA8_PROBE_BIN="${TMP_DIR}/fake_probe" ra8_hil_probe_bin)" "${TMP_DIR}/fake_probe" "RA8_PROBE_BIN override"
RA8_PROBE_BIN="${TMP_DIR}/no_such_probe" assert_rc 2 "missing RA8_PROBE_BIN fails closed" ra8_hil_probe_bin

touch "${TMP_DIR}/flash_ok.elf"
RA8_PROBE_BIN="${TMP_DIR}/fake_probe" ra8_hil_flash_image "ek-ra8d2" "000000000001" "${TMP_DIR}/flash_ok.elf" "${TMP_DIR}/probe_flash.log" 5 "test"
grep -qF -- "flash ${TMP_DIR}/flash_ok.elf --target ra8d2 --serial 000000000001 --verify --reset --run" "${TMP_DIR}/probe_flash.log" || {
  echo "FAIL: ra8_hil_flash_image args mismatch" >&2
  exit 1
}
pass=$((pass + 1))

RA8_PROBE_BIN="${TMP_DIR}/fake_probe" FAKE_PROBE_RC=3 assert_rc 3 "ra8_hil_flash_image propagates safety fence exit 3" ra8_hil_flash_image "ek-ra8d2" "000000000001" "${TMP_DIR}/flash_ok.elf" "${TMP_DIR}/probe_fence.log" 5 "test"
RA8_PROBE_BIN="${TMP_DIR}/fake_probe" FAKE_PROBE_RC=5 assert_rc 5 "ra8_hil_flash_image propagates verify mismatch exit 5" ra8_hil_flash_image "ek-ra8d2" "000000000001" "${TMP_DIR}/flash_ok.elf" "${TMP_DIR}/probe_verify.log" 5 "test"
RA8_PROBE_BIN="${TMP_DIR}/fake_probe" assert_rc 2 "ra8_hil_flash_image rejects missing image" ra8_hil_flash_image "ek-ra8d2" "000000000001" "${TMP_DIR}/missing.elf" "${TMP_DIR}/probe_miss.log" 5 "test"

# 3. J-Link device lookup
assert_eq "$(ra8_hil_jlink_device "ek-ra8d2")" "R7KA8D2KF_CPU0" "ek-ra8d2 device"
assert_eq "$(ra8_hil_jlink_device "fpb-ra8e1")" "R7FA8E1AF" "fpb-ra8e1 device"
assert_eq "$(ra8_hil_jlink_device "fpb-ra4t1")" "R7FA4T1BB" "fpb-ra4t1 device"
assert_rc 2 "unsupported board device" ra8_hil_jlink_device "bad-board"

# 4. GNU tool override & strip_elf_to_hex
cat <<'EOF' >"${TMP_DIR}/fake_objcopy"
#!/usr/bin/env bash
printf 'STRIPPED:%s\n' "$*" >"${@: -1}"
EOF
chmod +x "${TMP_DIR}/fake_objcopy"
assert_eq "$(ra8_hil_find_gnu_tool "arm-none-eabi-objcopy" "${TMP_DIR}/fake_objcopy")" "${TMP_DIR}/fake_objcopy" "override objcopy"

touch "${TMP_DIR}/app.elf"
RA8_OBJCOPY="${TMP_DIR}/fake_objcopy" ra8_hil_strip_elf_to_hex "${TMP_DIR}/app.elf" "${TMP_DIR}/app.out.hex"
grep -qF -- "--remove-section=.option_setting* -O ihex ${TMP_DIR}/app.elf ${TMP_DIR}/app.out.hex" "${TMP_DIR}/app.out.hex" || {
  echo "FAIL: strip_elf_to_hex did not pass expected objcopy args" >&2
  exit 1
}
pass=$((pass + 1))
assert_rc 2 "missing ELF strip" ra8_hil_strip_elf_to_hex "${TMP_DIR}/nope.elf" "${TMP_DIR}/nope.hex"

# 5. ra8_hil_run_jlink with stub JLinkExe
cat <<'EOF' >"${TMP_DIR}/fake_jlink"
#!/usr/bin/env bash
echo "JLINK_ARGS:$*"
echo "Programming flash ... Done."
EOF
chmod +x "${TMP_DIR}/fake_jlink"
touch "${TMP_DIR}/cmds.jlink"
RA8_JLINK_EXE="${TMP_DIR}/fake_jlink" ra8_hil_run_jlink "000000000001" "${TMP_DIR}/cmds.jlink" "${TMP_DIR}/flash.log" 5
grep -qF -- "-SelectEmuBySN 000000000001 -commanderscript ${TMP_DIR}/cmds.jlink" "${TMP_DIR}/flash.log" || {
  echo "FAIL: ra8_hil_run_jlink args mismatch" >&2
  exit 1
}
pass=$((pass + 1))

# 6. ra8_hil_check_flash_log (pass and fail cases)
assert_rc 0 "flash log pass" ra8_hil_check_flash_log "${TMP_DIR}/flash.log" "test"

printf 'Skipped. Contents already match\n' >"${TMP_DIR}/skip.log"
assert_rc 0 "flash log skipped-match pass" ra8_hil_check_flash_log "${TMP_DIR}/skip.log" "test"

printf '****** Error: Cannot connect to target\nProgramming flash ... Done.\n' >"${TMP_DIR}/err.log"
assert_rc 1 "flash log error fail" ra8_hil_check_flash_log "${TMP_DIR}/err.log" "test"

printf 'Connecting to J-Link...\n' >"${TMP_DIR}/incomplete.log"
assert_rc 1 "flash log missing marker fail" ra8_hil_check_flash_log "${TMP_DIR}/incomplete.log" "test"

# 7. deployment.yml probe_serial and UART device resolution
cat >"${TMP_DIR}/deployment.yml" <<'YAML'
version: 1
board_repositories:
  ek-ra8d2: bsikar/ra8-firmware
targets:
  ek-ra8d2:
    emulator_target: ek-ra8d2
    probe_serial: "000000000101"
  fpb-ra8e1:
    emulator_target: fpb-ra8e1
    probe_serial: 000000000202 # inline comment
    uart_device: "/dev/ttyACM99"
  fpb-ra4t1:
    emulator_target: fpb-ra4t1
    probe_serial: '000000000303'
YAML

assert_eq "$(ra8_hil_deployment_field "${TMP_DIR}/deployment.yml" "ek-ra8d2" "probe_serial")" "000000000101" "deployment ek-ra8d2 probe_serial"
assert_eq "$(ra8_hil_deployment_field "${TMP_DIR}/deployment.yml" "fpb-ra8e1" "probe_serial")" "000000000202" "deployment fpb-ra8e1 probe_serial with comment"
assert_eq "$(ra8_hil_deployment_field "${TMP_DIR}/deployment.yml" "fpb-ra4t1" "probe_serial")" "000000000303" "deployment fpb-ra4t1 single-quoted probe_serial"
assert_eq "$(ra8_hil_deployment_field "${TMP_DIR}/deployment.yml" "fpb-ra8e1" "uart_device")" "/dev/ttyACM99" "deployment fpb-ra8e1 uart_device"
assert_rc 1 "deployment missing field returns 1" ra8_hil_deployment_field "${TMP_DIR}/deployment.yml" "ek-ra8d2" "uart_device"
assert_rc 1 "deployment missing board returns 1" ra8_hil_deployment_field "${TMP_DIR}/deployment.yml" "no-such-board" "probe_serial"
assert_rc 1 "deployment missing file returns 1" ra8_hil_deployment_field "${TMP_DIR}/missing.yml" "ek-ra8d2" "probe_serial"

mkdir -p "${TMP_DIR}/by-id"
: >"${TMP_DIR}/by-id/usb-SEGGER_J-Link_000000000101-if00"
# shellcheck disable=SC2016  # child bash expands vars
got_dep="$(env -u RA8_HIL_SERIAL -u RA8_HIL_SERIAL_EK_RA8D2 -u RA8_PROBE_SERIAL -u JLINK_SN -u RA8_CONSOLE_TTY -u RA8_HIL_UART_DEV \
  RA8_HIL_SERIAL_BY_ID_DIR="${TMP_DIR}/by-id" \
  bash -c '. "$1"; ra8_hil_apply_deployment_env "$2" "ek-ra8d2"; printf "%s|%s|%s\n" "${RA8_HIL_SERIAL:-}" "${RA8_CONSOLE_TTY:-}" "${RA8_HIL_UART_DEV:-}"' \
  _ "${SCRIPT_DIR}/lib/jlink_common.sh" "${TMP_DIR}/deployment.yml")"
assert_eq "$got_dep" "000000000101|${TMP_DIR}/by-id/usb-SEGGER_J-Link_000000000101-if00|${TMP_DIR}/by-id/usb-SEGGER_J-Link_000000000101-if00" "apply_deployment_env resolves serial and by-id UART"

# Explicit env serial and UART take precedence over deployment.yml
# shellcheck disable=SC2016  # child bash expands vars
got_ovr="$(env -u RA8_HIL_SERIAL -u RA8_PROBE_SERIAL -u JLINK_SN -u RA8_HIL_UART_DEV \
  RA8_HIL_SERIAL_EK_RA8D2="000000009999" RA8_CONSOLE_TTY="/dev/ttyCUSTOM0" \
  RA8_HIL_SERIAL_BY_ID_DIR="${TMP_DIR}/by-id" \
  bash -c '. "$1"; ra8_hil_apply_deployment_env "$2" "ek-ra8d2"; printf "%s|%s|%s\n" "${RA8_HIL_SERIAL:-}" "${RA8_CONSOLE_TTY:-}" "${RA8_HIL_UART_DEV:-}"' \
  _ "${SCRIPT_DIR}/lib/jlink_common.sh" "${TMP_DIR}/deployment.yml")"
assert_eq "$got_ovr" "|/dev/ttyCUSTOM0|" "apply_deployment_env preserves explicit overrides"

echo "test_jlink_common.sh: PASS (${pass} assertions)"
