# elc_event_fpb_ra4t1

Exercises the RA4T1 Event Link Controller (`ELC` @ `0x4008_2000`) by linking
Software Event 0 (`0x0B5`) to both `GPT_A` (slot 0) and `ADC0_A` (slot 8),
triggering `ELSEGR0`, and verifying that `GPT0` starts and `ADC120` completes a
hardware-triggered scan raising `ADC0_SCAN_END` (`0x160`).

## Verification
- Mode: `jlink_memprobe` (`g_elc_event_pass`, `min_advance = 3`, `failure_symbol = g_elc_event_fail`).
