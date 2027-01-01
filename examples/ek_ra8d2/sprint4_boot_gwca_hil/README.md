# sprint4_boot_gwca_hil

Physical `star-hil` bench test app verifying Sprint 4 boot, flash, and Ethernet GWCA
safety invariants on EK-RA8D2 (`RA8FW-2666`):
1. Armv8-M MPU enabled (`ra8_mpu.isEnabled()`) with boot map applied.
2. Code-MRAM flash controller status (`ra8_flash_init` + `ra8_flash_get_status`) and
   SAU region configuration readback.
3. Ethernet GWCA 32-byte cache-line aligned descriptor ring (`align(32)`) initialization
   via `ra8_eth_gwca_init_ring` + buffer attachment.

- Expected PASS banner: `sprint4_boot_gwca_hil: ALL PASS`
- Expected FAIL patterns: `FAIL`, `HardFault`, `TIMEOUT`
- Required SW4 profile: `default`
