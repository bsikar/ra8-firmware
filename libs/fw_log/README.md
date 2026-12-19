# `fw_log` — Structured Kernel Logger, Crashdump Recorder & Power Governor

Pure freestanding-compatible Zig (`thumb-freestanding-eabihf`, Cortex-M85, zero heap, zero C) covering:

- **`RA8FW-1813` (`src/ring_log.zig`):** Fixed-capacity structured ring-buffer kernel logger with per-subsystem log levels (`FilterLevel` override over global level), monotonic sequence numbering, drop accounting, and CRC-32-protected panic flash flush (`FLLG` v1 format).
- **`RA8FW-1814` (`src/crashdump.zig`):** Persistent post-mortem crashdump recorder (`RA8C` v1 little-endian binary format) capturing `R0..R12`, `SP`, `LR`, `PC`, `xPSR`, `MSP`, `PSP`, `PRIMASK`, `CONTROL`, `EXC_RETURN`, SCB fault status registers (`CFSR`, `HFSR`, `DFSR`, `MMFAR`, `BFAR`, `AFSR`, `SFSR`, `SFAR`), bounded stack slice (up to 512 bytes), active task ID/name, and trailing IEEE 802.3 CRC-32. Decoded on the host by `ra8_gen crash-decode` (`RA8FW-1815`).
- **`RA8FW-1816` (`src/power.zig`):** Deterministic power-state governor (`Active`, `LightSleep`, `DeepSleep`, `Hibernation`) with fixed-capacity refcounted wake-locks, prepare-veto hooks, wake-reason tracking, and state residency accounting.

## Verification Status

### Host Unit & Integration Suite (`RA8FW-1817`)

- **Executed in-repo (`zig build test -j1`, `zig build check-freestanding -j1`):**
  - Ring-buffer wraparound, per-subsystem filtering, and panic flash flush round-trip + bit-flip CRC rejection.
  - Crashdump capture over simulated NOR flash (enforcing erase-before-write and 1->0 bit programming rules), reboot recovery, torn-write power-loss rejection, and post-upload slot clearing.
  - Power governor idle progression across all four states, nested wake-lock refcounting, underflow rejection, prepare veto, and wake-on-lock-acquire recovery.
- **External `ra8-emulator` EIL status:**
  - **Pending external `bsikar/ra8-emulator` EIL run.** Hardware exception vector entry, emulated SCB fault register latching, and emulated flash peripheral persistence require the external `ra8-emulator` harness and are NOT executed by this library's host test binary.

### EK-RA8D2 Physical Hardware HIL Validation Checklist (`RA8FW-1818`)

> **Status: PENDING PHYSICAL EK-RA8D2 BENCH HARDWARE (`star-hil`, SEGGER J-Link `001086567198`).**
> No silicon execution has been performed in this branch; all boxes below remain unchecked until verified on physical EK-RA8D2 silicon.

1. **Interactive Diagnostics Shell over USB-CDC & UART (`RA8FW-1812`):**
   - [ ] Connect host terminal to EK-RA8D2 USB-CDC ACM and SCI UART console (`115200 8N1`).
   - [ ] Verify prompt, line editing (Backspace/DEL, Ctrl-C, Ctrl-U, Up/Down history), and zero-heap execution of `ps`, `top`, `mem`, `df`, `ls`, `cat`, `ping`, `netstat`, `dmesg`, `reboot`.
   - [ ] Confirm `mem` reports zero dynamic heap usage and zero linker `malloc`/`_sbrk` symbols.
2. **Crashdump Persistence & Host Symbolization (`RA8FW-1814`, `RA8FW-1815`):**
   - [ ] Trigger a controlled MemManage/BusFault on EK-RA8D2 and verify panic flash flush (`FLLG`) + crashdump slot write (`RA8C`) complete before watchdog/reset.
   - [ ] Power-cycle / reset EK-RA8D2, verify reboot recovery detects the valid `RA8C` record with matching CRC-32, and dump the binary record over shell/J-Link.
   - [ ] Run `ra8_gen crash-decode <dump.bin> --elf <ek-ra8d2-fw.elf>` on the host and confirm `PC`/`LR`/stack candidates resolve to expected DWARF file:line symbols.
   - [ ] Clear crashdump slot and confirm subsequent clean boot reports no stale crashdump.
3. **Deep-Sleep Wake Recovery & Wake-Locks (`RA8FW-1816`):**
   - [ ] Acquire USB-CDC wake-lock (`Active`) and verify governor blocks `LightSleep`/`DeepSleep` entry during idle.
   - [ ] Release wake-locks, observe deterministic `Active -> LightSleep -> DeepSleep` transition, and measure actual bench current draw (record observed mA/uA only after physical measurement — never extrapolate).
   - [ ] Trigger RTC and GPIO wake interrupts from `DeepSleep`, confirm clean resume to `Active`, verify SRAM retention and `dmesg` continuity, and verify `residencyUs()` counters advance monotonically.

## EK-RA8D2 Silicon HIL (`RA8FW-1818`, 2026-12-19)

Validated on `star` EK-RA8D2 (`001086567198`, 1 GHz, `examples/ek_ra8d2/hw_validated/hil/fw_sys_diag_hil`):

- `SYSDIAG_METRIC|cpu_hz=1000000000|ring_entries=3|dump_bytes=180|shell_bytes=5|cyccnt=30688`
- `fw_sys_diag_hil: ring=3 dump=ok pwr=ok shell=ok PASS`
