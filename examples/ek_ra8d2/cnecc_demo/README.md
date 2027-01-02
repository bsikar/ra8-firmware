# cnecc_demo

Exercises the `ra8_hal.cnecc` CANFD MRAM ECC controller driver on EK-RA8D2
without raw MMIO bypasses:

- Initializes both CNECC instances with 1-bit correction and 1-bit/2-bit IRQ enables.
- Validates status readback, correction permission toggling, and IRQ enable updates.
- Computes and verifies ECC checksums over an aligned SRAM buffer, including mismatch detection.
- Verifies error handler registration, dispatch counters, counter reset, standby save/restore,
  test-mode query/disable, and invalid-argument rejection.

Expected UART output: `cnecc: init=ok verify=ok standby=ok PASS`.
