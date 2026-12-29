# Espresso RA8D2 M85 1024x600 GLCDC Dashboard (`RA8FW-2085`)

Pure-Zig freestanding UI targeting the 7.0" `ER-TFT070-6` (`1024x600` Parallel
RGB + Capacitive Touch) on `RA8D2` Cortex-M85 using on-chip 2 MB SRAM with
zero external SDRAM.

## Memory Budget (Zero External SDRAM)

- `ER-TFT070-6` resolution: `1024 x 600` (614,400 px), 60 Hz (`h_front=160,
  h_back=160, h_sync=4, v_front=12, v_back=23, v_sync=3`).
- Two compile-time selectable framebuffer modes, both exactly `1,228,800` bytes
  (`1.17 MiB`), leaving `> 860 KiB` of RA8D2's `2,097,152`-byte on-chip SRAM
  for M85 runtime, networking buffers, and M33 safety core:
  - `.clut8_double`: 2 x 8-bit GLCDC CLUT buffers (`2 x 614,400 B`) with
    256-entry RGB888 CLUT palette and tear-free VSYNC page flip.
  - `.rgb565_single`: 1 x 16-bit RGB565 buffer (`1,228,800 B`) with coalesced
    dirty-rectangle VSYNC updates.

## v1 Screens

1. **Home / Ready:** High-contrast 6:30 AM boiler temp readout, 4 curated v1
   profiles (`9-Bar Flat`, `Blooming`, `Londinium`, `Turbo`), BLE scale status
   & tare button, Standby/Preheat toggle, and 1-click Auto-Backflush.
2. **Live Shot View:** Real-time 10-20 Hz time-series chart plotting pressure
   (bar), flow (mL/s), weight (g), and boiler temperature (C), giant shot
   timer, phase badge, and large Manual Stop target.
3. **Schedule & Settings:** Per-day (Sun-Sat) wake schedule editor (synced to
   M33 MRAM via `ESP1` shared-SRAM IPC), DreamSteam target (`145.0-150.0 C`),
   BLE scale pairing controls, and OTA status card.

## Build & Verify

```sh
cd apps/espresso/ui
zig build test
zig build check-freestanding
```
