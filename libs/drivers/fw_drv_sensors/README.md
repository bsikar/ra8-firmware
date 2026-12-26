# `fw_drv_sensors`

Standalone zero-dependency pure-Zig touch, cover, ambient light, motion sensor
IC drivers, `'SCAL'` NVM calibration codec, and unified fault-isolated
`SensorHub` for Rev 1.1 E-Ink handheld systems. Host-testable over deterministic
mock bus traits and freestanding Cortex-M85 compatible with zero dynamic
allocation.

## Included Modules

- `bus.zig` -- Minimal vtable traits (`I2cBus`, `GpioPin`, `Clock`) and error sets.
- `mock.zig` -- Fixed-buffer mocks (`MockI2c`, `MockGpio`, `MockClock`) including `TT21100` HID packet queue, `OPT4001` 16-bit BE word registers, and `LIS2DTW12` byte-addressed burst registers.
- `tt21100.zig` -- Parade `TT21100` (`0x24`) 10-contact capacitive multi-touch driver aligned with `bsikar/ra8-dap-ereader/emu/ics/tt21100.zig`: `I_off` power/reset sequencing, bounded HID report decode, contact ID tracking, palm rejection, and gesture recognizer (tap, double-tap, long-press, pinch-zoom, edge swipes for QuickShade/back/page-turn).
- `hall_cover.zig` -- Magnetic Hall cover sensor (`DRV5032` on `COVER_INT_N`) with asymmetric hysteresis debounce and open-wake / close-sleep edge events.
- `als.zig` -- Ambient light sensor (`TI OPT4001` `0x44`) I2C driver with integer milli-lux decode, 4-bit CRC validation, EMA filter, and perceptual auto-frontlight brightness/CCT target curve for dual `TPS61165` channels.
- `accel.zig` -- 3-axis accelerometer (`ST LIS2DTW12` `0x18`) I2C driver with dead-band hysteresis orientation state machine (`portrait`/`landscape_cw`/`portrait_inv`/`landscape_ccw` matching `fw_drv_display.blit` 0/90/180/270 deg) and free-fall drop / high-G shock detection.
- `calibration.zig` -- Per-unit touch bezel offset/scale/swap/invert, ALS glass lux scalar & dark offset, accel orthogonal axis-mount remap matrix & zero-g bias, and IEEE CRC-32 `'SCAL'` fixed 44-byte NVM codec.
- `sensor_hub.zig` -- Unified zero-heap `SensorHub` composing all 4 sensors into a single `poll(now_ms)` tick emitting semantic OS events (`touch`, `gesture`, `cover_wake`, `cover_sleep`, `orientation_changed`, `auto_frontlight_target`, `drop_impact`, `sensor_fault`) with per-sensor fault isolation.

## Quick Verification

```sh
zig build test
zig build freestanding-check
```
