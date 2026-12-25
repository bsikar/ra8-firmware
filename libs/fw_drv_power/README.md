# `fw_drv_power`

Standalone pure-Zig power, thermal, and USB-C PD IC driver library for 2S LiPo
handheld systems. Designed with zero external runtime dependencies, zero dynamic
allocation, mock-bus host testability, and Cortex-M85 freestanding compatibility.

## Included Modules

- `bus.zig` -- Minimal vtable traits (`I2cBus`, `GpioPin`, `Clock`) and error sets.
- `mock.zig` -- Deterministic fixed-buffer mocks (`MockI2c`, `MockGpio`, `MockClock`) for host testing.
- `bq25798.zig` -- TI BQ25798 2S buck-boost charger driver (`0x6B`): 2S LiPo voltage/current safety clamps (`6.0-8.4 V`, `<= 2.0 A` charge, `<= 3.3 A` input), charge enable/HIZ suspend, VBUS/VSYS/VBAT/IBAT/IBUS/TDIE ADC decode, and watchdog/fault handling.
- `max17261.zig` -- Analog Devices MAX17261 ModelGauge m5 fuel gauge driver (`0x36`): SoC %, remaining/full mAh, time-to-empty/full, cell/pack voltage, current, temperature, 15%/8% low-battery nag hysteresis policy, and POR detection/EZ initialization.
- `tps25751s.zig` -- TI TPS25751S USB-C PD controller driver (`0x20`/`0x21`): 5V/9V/12V/15V/20V contract negotiation status, source/sink role, `desktop_amp_capable` gating (`>= 20 W` active sink PD contract with zero faults), overcurrent/OVP/wet-port fault decoding, and contract transition tracking.
- `tmp1075.zig` -- TI TMP1075 temperature sensor driver (`0x49`): exact signed 12-bit Celsius decode, programmable alert/hysteresis thresholds, and tiered thermal policy (`.normal`, `.warm_throttle`, `.hot_disable_desktop_amp`, `.critical_shutdown`).
- `ltc2954.zig` -- Analog Devices LTC2954 pushbutton power controller interface: power-key debounce, `INT#`/`KILL#` hold latch, soft-shutdown handshake with timeout fallback, and irreversible critical shutdown latch.

## Quick Verification

```sh
zig build test
zig build -Dtarget=thumb-freestanding-eabihf -Dcpu=cortex_m85 -Doptimize=ReleaseSmall
```
