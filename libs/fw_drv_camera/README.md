# fw_drv_camera

Standalone pure-Zig, zero-dependency, freestanding camera driver library for
`ereader_rev1` (Raspberry Pi Camera Module 3 / `SC1223` on `RA8P1` `VIN0` +
dedicated `IIC1_CAM`).

## Modules

- `src/bus.zig`: Freestanding `I2cBus` (7-bit + 8-bit/16-bit register helpers),
  `GpioPin`, `Clock`, and optional `FlashAssist` callback traits plus mock test doubles.
- `src/imx708.zig`: Sony `IMX708` (`0x1A`) 2-lane MIPI CSI-2 sensor driver
  (`0x0708` chip ID check, `>=100 ms` low / `>=50 ms` high `PWUP` sequencing,
  24 MHz onboard XVCLK, `4608x2592` / `2304x1296` / `1536x864` / QBC HDR modes,
  ROI crop, atomic `GROUPED_PARAMETER_HOLD` AE updates, and PDAF packet parser).
- `src/dw9807.zig`: Dongwoon `DW9807` (`0x0C`) 10-bit VCM autofocus driver
  (`0..1023` DAC clamping, atomic 3-byte `MSB`+`LSB` burst writes, SAC
  anti-ringing step-rate control, standby/power-down).
- `src/af_controller.zig`: Hybrid PDAF + coarse-to-fine contrast autofocus
  state machine with bounded lens travel, mechanical settle gating, and an
  optional low-light `FlashAssist` hook (backed externally by `tps61052.zig` in
  `libs/fw_drv_display/`).

## Build & Verify

```bash
cd libs/fw_drv_camera
zig build test --summary all
zig build freestanding-check
```
