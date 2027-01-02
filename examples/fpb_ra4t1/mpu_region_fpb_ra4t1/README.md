# mpu_region_fpb_ra4t1

Exercises the Cortex-M33 Armv8-M PMSAv8 MPU (`0xE000_ED90`) on FPB-RA4T1:
verifies `MPU_TYPE.DREGION >= 8`, programs `MAIR0` (Normal WBWA + Device-nGnRnE),
configures Region 0 (32-byte aligned RW XN SRAM scratch region) and Region 1
(32-byte aligned RO XN SRAM buffer), enables `MPU_CTRL = PRIVDEFENA | ENABLE`,
and verifies register readback plus live data access integrity with zero faults.

## Verification
- Mode: `jlink_memprobe` (`g_mpu_region_pass`, `min_advance = 3`, `failure_symbol = g_mpu_region_fail`).
