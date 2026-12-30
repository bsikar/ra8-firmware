# shellcheck shell=bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# Shared board/serial resolution, ELF MRAM stripping, and JLinkExe runner helpers.

ra8_hil_resolve_board() {
  local board="$1" hint="$2"
  if [ -n "$board" ]; then
    printf '%s\n' "$board"
    return 0
  fi
  case "$hint" in
    *fpb_ra8e1* | *fpb-ra8e1*) printf 'fpb-ra8e1\n' ;;
    *fpb_ra4t1* | *fpb-ra4t1*) printf 'fpb-ra4t1\n' ;;
    *) printf 'ek-ra8d2\n' ;;
  esac
}

ra8_hil_default_serial() {
  local board="$1" serial="${2:-}" env_serial=""
  if [ -n "$serial" ]; then
    printf '%s\n' "$serial"
    return 0
  fi
  case "$board" in
    ek-ra8d2) env_serial="${RA8_HIL_SERIAL_EK_RA8D2:-${RA8_HIL_SERIAL:-${JLINK_SN:-}}}" ;;
    fpb-ra8e1) env_serial="${RA8_HIL_SERIAL_FPB_RA8E1:-${RA8_HIL_SERIAL:-${JLINK_SN:-}}}" ;;
    fpb-ra4t1) env_serial="${RA8_HIL_SERIAL_FPB_RA4T1:-${RA8_HIL_SERIAL:-${JLINK_SN:-}}}" ;;
    *)
      printf 'jlink_common.sh: unknown board %s (specify --serial)\n' "$board" >&2
      return 2
      ;;
  esac
  if [ -n "$env_serial" ]; then
    printf '%s\n' "$env_serial"
    return 0
  fi
  printf 'jlink_common.sh: J-Link serial required for board %s (pass --serial or set RA8_HIL_SERIAL / JLINK_SN)\n' "$board" >&2
  return 2
}

ra8_hil_jlink_device() {
  local board="$1"
  case "$board" in
    ek-ra8d2) printf 'R7KA8D2KF_CPU0\n' ;;
    fpb-ra8e1) printf 'R7FA8E1AF\n' ;;
    fpb-ra4t1) printf 'R7FA4T1BB\n' ;;
    *)
      printf 'jlink_common.sh: unsupported board %s\n' "$board" >&2
      return 2
      ;;
  esac
}

ra8_hil_find_gnu_tool() {
  local tool_name="$1" override_val="${2:-}"
  if [ -n "$override_val" ] && [ -x "$override_val" ]; then
    printf '%s\n' "$override_val"
    return 0
  fi
  if command -v "$tool_name" >/dev/null 2>&1; then
    command -v "$tool_name"
    return 0
  fi
  local cand
  for cand in /opt/arm-gnu-toolchain-*/bin/"$tool_name" \
    "${HOME:-}/opt"/arm-gnu-toolchain-*/bin/"$tool_name"; do
    if [ -x "$cand" ]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  return 1
}

ra8_hil_strip_elf_to_hex() {
  local elf_path="$1" out_hex="$2" objcopy_bin=""
  if [ ! -f "$elf_path" ]; then
    printf 'jlink_common.sh: ELF not found: %s\n' "$elf_path" >&2
    return 2
  fi
  if objcopy_bin="$(ra8_hil_find_gnu_tool arm-none-eabi-objcopy "${RA8_OBJCOPY:-}")"; then
    "$objcopy_bin" --remove-section=.option_setting* -O ihex "$elf_path" "$out_hex"
    return 0
  fi
  if command -v llvm-objcopy >/dev/null 2>&1; then
    llvm-objcopy --remove-section=.option_setting* -O ihex "$elf_path" "$out_hex"
    return 0
  fi
  if [ -f "${elf_path%.elf}.hex" ]; then
    cp -f "${elf_path%.elf}.hex" "$out_hex"
    return 0
  fi
  printf 'jlink_common.sh: objcopy not found to convert ELF %s\n' "$elf_path" >&2
  return 2
}

ra8_hil_run_jlink() {
  local serial="$1" cmd_file="$2" log_file="$3" timeout_s="${4:-0}"
  local jlink_bin="${RA8_JLINK_EXE:-JLinkExe}"
  local -a cmd=("$jlink_bin" -nogui 1 -SelectEmuBySN "$serial" -commanderscript "$cmd_file")

  if [ -z "${RA8_JLINK_EXE:-}" ]; then
    if id -nG 2>/dev/null | grep -qw "ra8-probe" || [ "$(id -u)" -eq 0 ]; then
      :
    elif sudo -n true >/dev/null 2>&1; then
      cmd=(sudo -n "${cmd[@]}")
    fi
  fi
  if [ "$timeout_s" -gt 0 ]; then
    timeout "${timeout_s}s" "${cmd[@]}" >"$log_file" 2>&1 || true
  else
    "${cmd[@]}" >"$log_file" 2>&1 || true
  fi
}

ra8_hil_check_flash_log() {
  local log_file="$1" label="$2"
  if grep -qE '\*\*\*\*\*\* Error|Cannot connect to the probe|could not be halted|RAMCode did not respond|Writing target memory failed|Failed to configure AP|Failed to prepare' "$log_file"; then
    printf '%s: J-Link error:\n' "$label" >&2
    tail -n 20 "$log_file" >&2
    return 1
  fi
  if ! grep -qE 'Programming flash.*Done\.|Skipped\. Contents already match|O\.K\.' "$log_file"; then
    printf '%s: J-Link flash completion marker missing:\n' "$label" >&2
    tail -n 20 "$log_file" >&2
    return 1
  fi
  return 0
}
