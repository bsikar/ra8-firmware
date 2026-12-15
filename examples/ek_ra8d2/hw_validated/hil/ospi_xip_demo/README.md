# ospi_xip_demo

Validates Cortex-M85 Thumb-2 execute-in-place (XIP) from on-board Octo-SPI
NOR flash (`IS25LX512M` on controller CS1, `0x90000000` XIP window) on
`ek-ra8d2`.

## What it proves

1. **Cold XIP persistence (`0x00200000` -> `0x90200000`):** Checks whether the
   24-byte Thumb-2 kernel and `"XIP1"` CRC-32 trailer are already present in
   CS1 flash (above `flash_journal` sector 0 and `usb_selftest_ospi` `0x100000`).
   On first boot (`cold=0`) it erases sector `0x200000` and programs the image;
   on subsequent boots after reset (`cold=1`) it executes directly from flash
   without reprogramming.
2. **MPU attributes (`XN=0`):** Installs the canonical 5-region boot map via
   `ra8_mpu_apply_boot_map()` and adds region 5 (`0x90000000`, 64 MiB, RO,
   `executable = true`, Normal WB/WA `attr_idx = 0`).
3. **Direct execution & I-cache toggle:** Configures `XSPI0` CS1 memory-mapped
   1S-1S-1S read (`CMCFG0CS1`, `CMCFG1CS1`, `BMCTL0 = 0x55`) and invokes the
   Thumb-2 kernel at `0x90200000` with L1 I-cache disabled and enabled,
   verifying both the captured `PC` (`0x90200000 <= pc < 0x90201000`) and
   deterministic arithmetic output.
4. **Fetch latency comparison:** Measures `DWT.CYCCNT` cycles for the identical
   24-byte kernel executing from MRAM (`mram_cyc`), uncached XIP
   (`xip_off_cyc`), and cached XIP (`xip_on_cyc`).
