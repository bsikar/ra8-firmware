# dmac_dtc_memcopy_fpb_ra4t1

Exercises both RA4T1 DMA engines in SRAM0:
1. `DMAC0` channel 0 (`0x4000_5000` + `DMA` `0x4000_5200`): 16-word (64-byte) software-triggered
   continuous transfer (`DMREQ = CLRS | SWREQ`) with word-for-word verification.
2. `DTC` (`0x4000_5400`): 1024-byte aligned vector table (`DTCVBR`) + transfer descriptor activated
   by `ELC` software event 0 (`0x0B5`) via `ICU.IELSR[2].DTCE`, verifying destination update and
   automatic `DTCE` clear on completion.

## Verification
- Mode: `jlink_memprobe` (`g_dmac_dtc_pass`, `min_advance = 3`, `failure_symbol = g_dmac_dtc_fail`).
