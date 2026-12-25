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
  `libs/drivers/fw_drv_display/`).

- `src/isp.zig`: Zero-heap RGGB/BGGR/GBRG/GRBG Bayer demosaic (2x2 preview bin
  for 8 Hz E-Ink viewfinder + bilinear full-res), 3x3 luminance sharpen, and
  16-gray tone-mapping curve outputting packed 4-bpp compatible with `fw_drv_display`.
- `src/exposure.zig`: Closed-loop AE metering (`IMX708` exposure & analog/digital
  gain steps, 50/60 Hz anti-banding, highlight-clip guard, and `TPS61052` flash
  pre-fire exposure scaling).
- `src/jpeg_encoder.zig`: Minimal zero-heap baseline DCT JFIF/JPEG encoder
  (grayscale + YCbCr 4:2:0, standard SOI/APP0/DQT/SOF0/DHT/SOS/EOI markers,
  bounded output slice).

- `src/exif.zig`: Zero-heap EXIF 2.32 / APP1 metadata writer, parser, and JPEG
  injector (orientation, timestamp, exposure time, ISO, `DW9807` AF VCM code,
  flash status, camera make/model).
- `src/burst_pipeline.zig`: Unified `CameraCapturePipeline` composing `Imx708`,
  `Dw9807`, `FlashDriver` (`TPS61052`), `AfController`, `AeController`, `isp`,
  `jpeg_encoder`, and `exif` with guaranteed reverse-order rail shutdown on error.
- `src/burst_timelapse.zig`: Zero-heap burst & timelapse capture FSM (EV quarter-stop bracketing, AE/AF lock, drift-free fixed-cadence timelapse with rail sleep/pre-wake, overrun interval-drop accounting, pause/resume, and fault latch).
- `src/ae_awb_guard.zig`: Closed-loop Gray-World Bayer AWB controller, dynamic 50/60 Hz mains flicker detector + exposure promotion guard, and lockstep AE+AWB convergence coordinator.
- `src/jpeg_budget.zig`: Bounded binary-search adaptive JPEG size-budget loop (grayscale & YCbCr 4:2:0, EXIF headroom reservation, stateful burst `RateController`).
- `src/fault_recovery.zig`: Stuck-sensor & bus-fault detector (timeouts, FNV-1a frozen-frame streak, all-`0x00`/`0xFF` dead-bus frames, I2C/chip-ID faults) with tiered soft-bounce -> reconfigure -> hard power-cycle -> safe-shutdown quarantine.

## Build & Verify

```bash
cd libs/drivers/fw_drv_camera
zig build test --summary all
zig build freestanding-check
```
