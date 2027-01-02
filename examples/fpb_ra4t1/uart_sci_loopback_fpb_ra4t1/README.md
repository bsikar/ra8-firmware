# uart_sci_loopback_fpb_ra4t1

Exercises RA4T1 classic 8-bit SCI UART (`SCI0` @ `0x4011_8000`) through `ra8_hal.sci_classic`:
verifies BRR calculation and enable-lock semantics, FIFO mode enable and self-clearing reset bits,
and real frame transmission with `SCI0_TXI` (`0x181`) and `SCI0_TEI` (`0x182`) ICU IRQ delivery.

## Verification
- Mode: `jlink_memprobe` (`g_uart_sci_pass`, `min_advance = 3`, `failure_symbol = g_uart_sci_fail`).
