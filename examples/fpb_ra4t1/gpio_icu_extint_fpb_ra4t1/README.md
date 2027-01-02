# gpio_icu_extint_fpb_ra4t1

Exercises FPB-RA4T1 GPIO (`PORT2` LED1/LED2, `PORT3` SW1) and ICU external interrupt
routing (`IRQCR9`, `IELSR0 = ICU_IRQ9 (0x00A)`): verifies LED2 output drive and `PORT2`
register readback, SW1 input read, `IRQCR9` falling-edge + digital filter config, and
software-pended NVIC `IRQ0_Handler` dispatch through the Cortex-M33 vector table.

## Verification
- Mode: `jlink_memprobe` (`g_gpio_icu_pass`, `min_advance = 3`, `failure_symbol = g_gpio_icu_fail`).
