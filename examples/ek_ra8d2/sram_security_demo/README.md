# sram_security_demo

Exercises the `ra8_hal` SRAM security attribution (`sram_security.zig`) and
bus-master MPU (`rmpu`) HAL drivers on EK-RA8D2 without raw MMIO bypasses:

- Initializes SRAM security attributes safely via `ra8_sram_init` with `apply_security = true`.
- Validates argument rejection on `ra8_sram_set_security`, `ra8_sram_set_boundary`,
  and `ra8_sram_attach_bank_handler`.
- Registers global and per-bank SRAM error handlers and verifies fan-out via
  `ra8_sram_dispatch` and `ra8_sram_dispatch_from_esr`.
- Configures and validates an RMPU bus-master region for DMAC0 over an aligned
  static buffer, including alignment/bounds rejection checks.

Expected UART output: `sram_security: cpscu=ok dispatch=ok rmpu=ok PASS`.
