# `fw_drv_display`

Standalone, zero-dependency, pure-Zig hardware IC driver library for the RA8P1
e-reader display, capacitive touch, dual-channel frontlight, and camera flash
subsystems.

All drivers target both **mock-bus host unit testing** and **freestanding
Cortex-M85 (`thumb-freestanding-eabihf`)** with zero heap allocation, zero
libc/newlib calls, and zero runtime floating-point (`libm`) dependencies.

## Hardware Mapping (`bsikar/ra8-hardware`)

| Module | IC / Panel | Interface & Address | Key Safety / Hardware Invariants |
|---|---|---|---|
| `src/tps651851.zig` | TI `TPS651851RSLR` | `I2C_PWR` (`0x68`, alt `0x48`) + `WAKEUP`, `PWRUP`, `VCOM_CTRL`, `PWRGOOD`, `INT_N` | Strict `V3P3 -> VNEG -> VEE -> VPOS -> VDDH -> VCOM` power-up and strict reverse power-down; 9-bit `VCOM` (`0..-5.11 V`) barcode calibration window clamp; die temp read; PG/UV/TSD fault abort |
| `src/ed060khe.zig` | E Ink Carta 1300 `ED060KHE` | 8-bit parallel (`1072×1448`, 16-gray, `PanelTransport` hook) | `INIT`/`GC16`/`GLR16`/`DU`/`A2` refresh modes; 4-pixel source-bus partial region alignment; weighted ghosting counter + auto-`GC16`; temperature-indexed LUT hook; guaranteed HV power-down on idle or mid-refresh error |
| `src/tt21100.zig` | Parade `TT21100-56LQI44` | `I2C_SENS` (`0x24`, 1.8V via `PCA9306DCUR`) + `TP_PWR_EN`, `TP_XRES_N`, `TP_INT_N` (`SN74AXC1T45DBVR` `I_off`) | Strict `XRES_N LOW -> TP_PWR_EN HIGH -> settle -> XRES_N HIGH -> POST` sequencing; blocks I2C while rail disabled; 10-contact multi-touch decode; palm rejection; panel-bounds validation; bounded IRQ drain |
| `src/tps61165.zig` | `2×` TI `TPS61165DBVR` | `FL_COOL_PWM` (7 LEDs) + `FL_WARM_PWM` (6 LEDs) | Comptime gamma-2.2 LUT (zero `libm`); brightness + color-temperature mixer with combined power cap; zero-flicker PWM frequency (`5..100 kHz`) and active duty floor; non-blocking soft ramp |
| `src/tps61052.zig` | TI `TPS61052DRCT` | `I2C_PWR` (`0x33`) + `FLASH_STROBE` (`FLASH_SYNC`) | `100 mA` torch / `500 mA` `200 ms` flash budget clamps; hardware `STIM` + software timeout auto-shutoff; mandatory cooldown; thermal lockout with hysteresis |
| `src/lut.zig` | E-Ink Panel Calibration | Pure Zig (zero `libm`) | Per-panel 16-gray gamma/contrast/black-point/white-point LUT across 6 temperature bands (`-10..+50 °C`) + 128-byte CRC-32 binary persistence |
| `src/dither.zig` | E-Ink Dithering Engine | Pure Zig (zero heap) | 16-gray & 1-bit (`A2`/`DU`) dithering routed through `lut.zig`: Floyd-Steinberg (serpentine/raster), Atkinson, 8×8 Bayer, and 8×8 Blue-Noise |
| `src/waveform_sched.zig` | Anti-Ghosting Scheduler | Pure Zig (`17×23` tiles) | Partial-update coalescing, per-tile ghosting & dark-to-light `GC16` escalation, post-panning settle pass, and temperature-scaled refresh timing hints |
| `src/blit.zig` | Packed 4-bpp Blitter | Pure Zig (zero heap) | 0/90/180/270 deg tile/surface rotation, masked 1-bpp glyph & color-keyed 4-bpp blit, aligned fills, integer rounded rects/borders, clip & dirty union |
| `src/pipeline.zig` | Unified `DisplayPipeline` | Pure Zig (zero heap) | End-to-end `blit -> lut -> dither -> waveform_sched -> TPS651851` HV-ready gate + quiet-idle HV auto-power-down + `TPS61165` warm/cool soft ramp |
| `src/diff_engine.zig` | Dirty-Tile Diff Engine | Pure Zig (64-bit fast scan) | Word-at-a-time 4-bpp frame diffing (`Surface` or streaming `FrameSource`), dark-to-light & mid-gray detection, coalesced tile runs feeding `WaveformScheduler` |
| `src/diagnostics.zig` | Display Diagnostics | Pure Zig (zero heap) | Hardware-safe `TPS651851` VCOM flicker sweep, live `GhostingTelemetry` snapshot, and 64-byte `'EWRC'` CRC-32 persistent refresh wear counters |

## Bus Traits & Mock Infrastructure

- `src/bus.zig`: Type-erased pure-Zig `I2cBus`, `GpioPin`, `PwmOut`, and `Clock` traits.
- `src/mock_bus.zig`: Deterministic zero-allocation mocks (`MockI2c`, `MockGpio`, `MockPwm`, `MockClock`) with a shared chronological `EventLog` and `PCA9306` power-gate emulation.

## Verification

```sh
zig fmt --check libs/drivers/fw_drv_display
zig build --build-file libs/drivers/fw_drv_display/build.zig test --summary all
zig build --build-file libs/drivers/fw_drv_display/build.zig check-freestanding
python3 scripts/checks/check_file_size.py libs/drivers/fw_drv_display/src/*.zig libs/drivers/fw_drv_display/build.zig
```

### Phase 5: Typography, UI Icon Pack & Transition Planner
- `src/bitmap_font.zig`: Zero-heap 4-bpp anti-aliased font metrics/renderer (proportional & monospace, word-wrap, ellipsis) and built-in 24-icon 16x16 4-bpp AA UI icon pack (`play`..`warning`) blitting directly onto `blit.Surface`.
- `src/transitions.zig`: Zero-heap bounded E-Ink transition planner (`page_turn_du_strip`, `gc16_anti_ghost_clear`, `dim_to_screensaver`, `wake_reveal`) coordinated with `WaveformScheduler`.

### Phase 6: Z-Ordered Layer Compositor
- `src/compositor.zig`: Zero-heap z-ordered E-Ink layer compositor (`app_viewport`, `status_bar`, `mini_audio_bar`, `quick_shade`, `modal_dialog` with 4x4 Bayer backdrop dither dim, `toast_banner`) with full & edge-band occlusion culling, clip intersection, single-pass Light/Dark inversion without double-draws, and `diff_engine` -> `WaveformScheduler` integration.

### Phase 7: Screensaver & Thumbnail Card Grid
- `src/thumb_grid.zig`: Zero-heap 4-bpp image downsampler (`area_box`, `bilinear`, `nearest`) and card-grid layout/hit-test/renderer for library covers and camera gallery thumbnails (selection border, unread/progress pills, clipping).
- `src/screensaver.zig`: Zero-heap sleep/power-off E-Ink screensaver renderer (`book_cover`, `clock_badge`, `charging_badge`, `critical_warning`) coordinated with `TransitionPlanner` and `WaveformScheduler` for clean `GC16` clear -> HV power-down finish.

### Phase 8: Core 4-bpp E-Ink Widgets & Unified Hit-Testing
- `src/widgets.zig`: Zero-heap 4-bpp E-Ink UI widgets (`ListRow` with chevron/toggle/slider, `TabBar`, `ProgressBar`, focus-bordered `Button`, `TextInput` with selection highlight and caret) + Light/Dark `Palette` and unified `HitMap` touch hit-testing.
