# poeg_shutoff_fpb_ra4t1

Exercises RA4T1 Port Output Enable for GPT (`POEG0` @ `0x4008_A000`) coupled with
`GPT16E0`: triggers software shutoff (`POEGG0.SSF`), verifies shutoff status flag
and `POEG0_EVENT` (`0x0B7`) interrupt delivery, then clears `SSF` to confirm clean
recovery across repeated cycles.

## Verification
- Mode: `jlink_memprobe` (`g_poeg_shutoff_pass`, `min_advance = 3`, `failure_symbol = g_poeg_shutoff_fail`).
