# wdt_window_fpb_ra4t1

Exercises RA4T1 Watchdog Timer (`WDT` @ `0x4008_3400`): programs `WDTCR` (16384 cycles,
PCLKB/64, 0%-100% refresh window), `WDTRCR` (interrupt mode), and `WDTCSTPR`, starts the
watchdog with the `0x00`/`0xFF` refresh sequence, verifies active countdown via `WDTSR.CNTVAL`,
and performs repeated clean refreshes with zero underflow (`UNDFF`) or refresh (`REFEF`) faults.

## Verification
- Mode: `jlink_memprobe` (`g_wdt_window_pass`, `min_advance = 3`, `failure_symbol = g_wdt_window_fail`).
