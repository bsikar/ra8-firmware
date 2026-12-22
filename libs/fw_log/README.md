# fw_log

Structured kernel logger, persistent crashdump recorder, and power-state
governor (pure freestanding Zig; see [`libs/README.md`](../README.md) for
build/test conventions):

- **`src/ring_log.zig` (`RA8FW-1813`):** Fixed-capacity ring-buffer logger with
  per-subsystem `FilterLevel` overrides, monotonic sequence numbers, drop
  accounting, and CRC-32 panic flash flush (`FLLG` v1).
- **`src/crashdump.zig` (`RA8FW-1814`):** Persistent post-mortem crashdump
  recorder (`RA8C` v1 LE) capturing core registers, SCB fault status registers,
  up to 512 B of stack, task ID/name, and CRC-32; decoded on host via
  `ra8_gen crash-decode` (`RA8FW-1815`).
- **`src/power.zig` (`RA8FW-1816`):** Deterministic power governor (`Active`,
  `LightSleep`, `DeepSleep`, `Hibernation`) with fixed-capacity refcounted
  wake-locks, prepare-veto hooks, wake reasons, and residency accounting.

## Verification Status

- **Host & freestanding (`RA8FW-1817`):** Ring-log wraparound/filtering/CRC
  panic flush, crashdump NOR erase/program/torn-write recovery, and power
  governor transitions pass in-repo host and Cortex-M85 freestanding builds.
- **EK-RA8D2 Silicon HIL (`RA8FW-1818`, 2026-12-19):** Validated on `star`
  EK-RA8D2 (`001086567198`, 1 GHz,
  `examples/ek_ra8d2/hw_validated/hil/fw_sys_diag_hil`):
  - `SYSDIAG_METRIC|cpu_hz=1000000000|ring_entries=3|dump_bytes=180|shell_bytes=5|cyccnt=30688`
  - `fw_sys_diag_hil: ring=3 dump=ok pwr=ok shell=ok PASS`
- **Extended bench items:** Full MemManage/BusFault panic-reset dump + host
  `crash-decode` symbolization and measured bench current draw in `DeepSleep`
  remain tracked as extended HIL validation steps.
