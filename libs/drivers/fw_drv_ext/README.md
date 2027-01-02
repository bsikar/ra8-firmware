# `fw_drv_ext`

Standalone, zero-heap, freestanding ARMv8-M off-chip IC driver library operating over abstract bus traits (`SpiBus`, `I2cBus`, `GpioPin`, `Clock`) with zero direct MMIO accesses.

## Drivers

- **`max31865`** (`src/max31865.zig`): SPI RTD-to-digital converter supporting 2/3/4-wire Pt100 and Pt1000 sensors, configurable reference resistor (`R_REF`), full IEC 60751 Callendar-Van Dusen temperature conversion (positive and negative ranges), fault thresholds, open/short/out-of-range/SPI fault classification, and transient SPI error flagging.
- **`nau7802`** (`src/nau7802.zig`): I2C 24-bit dual-channel load-cell/scale ADC (`0x2A`) with `PU_CTRL` power-up sequencing, LDO/PGA/SPS configuration, internal/offset/gain calibration, 24-bit signed conversion, tare/scale calibration, and flow-rate estimation.
- **`gt911`** (`src/gt911.zig`): I2C 5-point capacitive touch controller (`0x5D` / `0x14`) with INT/RST address-strap sequencing, product ID verification (`0x8140`), status and multi-touch point reads (`0x814E`/`0x814F`), mandatory buffer clear, coordinate transforms (swap/invert/clamp), and single-touch press/move/release tracking.
- **`pcf85063`** (`src/pcf85063.zig`): I2C external real-time clock (`0x51`) with BCD calendar read/write, leap-year date validation, oscillator-stop (`OS`) flag integrity checks, alarm and countdown timer configuration, `CLKOUT` frequency selection, oscillator offset trim, and battery-backed RAM byte access.
- **`ac_zero_cross`** (`src/ac_zero_cross.zig`): Deterministic 50/60 Hz zero-cross tracker, glitch filter, mains-loss guard, full-cycle Bresenham SSR/TRIAC modulator (zero DC bias), optional BLDC tachometer stall monitor, and watchdog-safe fail-off state.

## Building & Testing

```sh
zig build test
zig build freestanding-check
```
