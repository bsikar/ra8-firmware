# agt_periodic_fpb_ra4t1

Exercises RA4T1 Low-Power Asynchronous General Purpose Timer (`AGT0` @ `0x400E_8000`)
in periodic timer mode with compare-match A enabled (`AGTCMSR.TCMEA`) and both
`AGT0_INT` (`0x040`) and `AGT0_COMPARE_A` (`0x041`) routed through ICU `IELSR0..1`.

## Verification
- Mode: `jlink_memprobe` (`g_agt_periodic_pass`, `min_advance = 3`, `failure_symbol = g_agt_periodic_fail`).
