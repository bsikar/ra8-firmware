# bkup_tamper_demo

Exercises the `ra8_hal.bkup` VBATT tamper detection driver (`bkup_tamper.zig`)
on EK-RA8D2 without raw MMIO bypasses:

- Validates argument rejection on `tamperInit`, `ra8_bkup_set_input_enable`,
  and `ra8_bkup_read_input`.
- Initializes non-destructive RTCIC tamper monitoring (noise canceller enabled,
  no HUK zeroization or backup clear).
- Toggles channel input enable, reads RTCIC0..2 input states, and cleanly disables
  tamper monitoring via `tamperDisable`.

Expected UART output: `bkup_tamper: init=ok io=ok disable=ok PASS`.
