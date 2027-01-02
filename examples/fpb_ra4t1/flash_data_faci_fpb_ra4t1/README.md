# flash_data_faci_fpb_ra4t1

Exercises RA4T1 FACI (`ra8_hal.faci`) against the last 64-byte scratch block of
on-chip Data Flash (`0x0800_0FC0..0x0800_0FFF`): enters Data Flash P/E mode,
erases the block, runs FACI blank-check (`0x71`, asserting `FBCSTAT == 0`), programs
4 halfwords via `hal.faci.programHalfwords`, re-runs blank-check (`FBCSTAT == 1`),
exits P/E mode, and verifies direct readback of both 32-bit words.
Physical flash P/E cycles are capped at 3 to avoid bench flash wear.

## Verification
- Mode: `jlink_memprobe` (`g_faci_pass`, `min_advance = 3`, `failure_symbol = g_faci_fail`).
