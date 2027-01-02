# rtt_log_fpb_ra4t1

Initializes a SEGGER RTT-compatible SRAM control block (`s_rtt_cb`, `s_rtt_up_buf`),
validates the Cortex-M33 CPUID (`partno == 0xD21`) and RA4T1 Factory Flash Part Number
Register (`0x0100_80F0` starting with `"R7FA4T1"`), and emits structured RTT log records
ending with `"rtt_log_fpb_ra4t1: PASS"`.

## Verification
- Mode: `rtt_scrape` (`ra8_probe rtt`, `buf_symbol = "s_rtt_up_buf"`, `buf_bytes = 256`).
- `expect = "rtt_log_fpb_ra4t1: PASS"`, `expect_negative = .{ "HardFault", "BusFault", "FAIL" }`.
