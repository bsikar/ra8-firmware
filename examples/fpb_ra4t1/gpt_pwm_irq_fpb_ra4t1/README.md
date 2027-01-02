# gpt_pwm_irq_fpb_ra4t1

Exercises RA4T1 16-bit Enhanced GPT (`GPT16E0` @ `0x4016_9000`) in saw-wave PWM mode
with compare-match A (`GTCCRA`) and cycle-overflow (`GTPR`) interrupts routed through
the RA4T1 ICU (`IELSR0..1`) into Cortex-M33 NVIC `IRQ0_Handler` and `IRQ1_Handler`.

## Verification
- Mode: `jlink_memprobe` (`g_gpt_pwm_pass`, `min_advance = 3`, `failure_symbol = g_gpt_pwm_fail`).
- Checks `GTPR`/`GTCCRA`/`GTCCRB` register readback, live `GTCNT` progression, and
  monotonic delivery of both compare-match A (`0x0C0`) and overflow (`0x0C6`) IRQs.
