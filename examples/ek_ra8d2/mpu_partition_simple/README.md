# mpu_partition_simple

Single-region MPU read-only partition with fault recovery.

Installs a 32-byte read-only MPU region over a SRAM scratch buffer and deliberately writes to it; a recovering MemManage handler skips the store, leaves CFSR.MMFSR latched, and the app then heartbeats at 1 Hz and toggles LED1.

## Verification

The gate is the app-root `verify.zon`; verified through `ra8_probe memprobe` (`.mode = .jlink_memprobe`).

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
