# lpm_sleep_wake_fpb_ra4t1

Exercises RA4T1 Low Power Mode (`SYSC.SBYCR` Sleep mode with `PRCR.PRC1` protection)
paired with `AGT0` periodic wake interrupts (`AGT0_INT` `0x040` via `ICU.IELSR0` +
`ICU.WUPEN0`): enters Sleep mode via `WFI` and verifies deterministic wakeups across
repeated sleep/wake cycles.

## Verification
- Mode: `jlink_memprobe` (`g_lpm_sleep_pass`, `min_advance = 3`, `failure_symbol = g_lpm_sleep_fail`).
