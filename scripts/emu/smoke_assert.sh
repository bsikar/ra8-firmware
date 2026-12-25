#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
# shellcheck shell=bash
#
# scripts/emu/smoke_assert.sh -- generic run assertions shared by every app class.
#
# SOURCED, NEVER EXECUTED. scripts/emu/smoke.sh is the only entry point; it
# sets ROOT / emu_dir / emu before sourcing, and owns the app list, the build
# phase and the summary.

# A "halt loop" is any firmware give-up spin: the per-app <app>_panic_halt, the
# shared lcd_panic_halt / ra8_exception_halt_loop, or a fault trap
# (HardFault_Handler / Default_Handler). A final PC inside one means a bring-up
# step failed and the firmware gave up. Resolve their address ranges from the
# ELF (nm -S yields each symbol's size) so the check is accurate per app rather
# than a hard-coded address window (which only happened to fit the single-file
# display demos). Pure bash + nm (arm-none-eabi-nm / llvm-nm / nm); no gawk-only strtonum.
_smoke_find_nm() {
  local cand
  for cand in "${RA8_NM:-}" arm-none-eabi-nm llvm-nm nm; do
    [ -n "$cand" ] || continue
    if command -v "$cand" >/dev/null 2>&1; then
      command -v "$cand"
      return 0
    fi
  done
  return 1
}

pc_in_halt_loop() { # elf pcval -> 0 (true) if PC is inside a halt/fault symbol
  local elf="$1" pcval="$2" nm_bin addr size _type name lo hi
  nm_bin="$(_smoke_find_nm)" || return 1
  while read -r addr size _type name; do
    [ -z "$name" ] && continue # 3-field (sizeless) line: skip
    case "$name" in
      *panic_halt | *_halt_loop | HardFault_Handler | Default_Handler) ;;
      *) continue ;;
    esac
    lo=$((16#$addr))
    size=$((16#$size))
    [ "$size" -eq 0 ] && size=4
    hi=$((lo + size))
    if [ "$pcval" -ge "$lo" ] && [ "$pcval" -lt "$hi" ]; then
      return 0
    fi
  done < <("$nm_bin" -nS "$elf" 2>/dev/null)
  return 1
}

# Count distinct RGB pixels in a P6 PPM. A blank / failed render collapses to a
# handful of colors; a real UI frame has dozens+. Delegates to the native Zig
# tools/ra8_emu_hil helper so the check runs identically on macOS and Linux.
count_ppm_colors() { # ppm-path -> distinct color count on stdout (0 on error)
  # shellcheck disable=SC2154  # ROOT is set by scripts/emu/smoke.sh before sourcing
  local tool="${ROOT}/scripts/emu/ra8_emu_hil.sh"
  "$tool" ppm-colors --ppm "$1" 2>/dev/null || echo 0
}
