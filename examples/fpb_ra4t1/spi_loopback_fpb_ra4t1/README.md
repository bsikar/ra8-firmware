# spi_loopback_fpb_ra4t1

Exercises RA4T1 classic RSPI (`SPI0` @ `0x4011_A000`) using both on-chip hardware loopback
modes requiring zero external wiring:
- Normal loopback (`SPPCR.SPLP2 = 1`): asserts byte-for-byte `rx == tx`.
- Inverted loopback (`SPPCR.SPLP = 1`): asserts byte-for-byte `rx == ~tx`.
Also verifies `SPI0_RXI` (`0x1C4`) ICU interrupt delivery on every frame.

## Verification
- Mode: `jlink_memprobe` (`g_spi_loopback_pass`, `min_advance = 3`, `failure_symbol = g_spi_loopback_fail`).
