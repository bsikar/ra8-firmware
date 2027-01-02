# adc_dac_fpb_ra4t1

Exercises RA4T1 analog peripherals using `ra8_hal.adc12` and `DAC12` (`0x4017_1000`):
1. Configures `DAC12` channel 0 in right-aligned and left-aligned modes with `DAOE0` enable
   and verifies `DADR0`/`DACR`/`DADPR` readback.
2. Initializes `ADC120` via `hal.adc12.init`, enables internal temperature sensor (`ADTSDR`)
   and internal reference voltage (`ADOCDR`), runs single-scan conversion via
   `hal.adc12.startAndRead`, verifies 12-bit sample bounds and `ADC0_SCAN_END` (`0x160`) IRQ.

## Verification
- Mode: `jlink_memprobe` (`g_adc_dac_pass`, `min_advance = 3`, `failure_symbol = g_adc_dac_fail`).
