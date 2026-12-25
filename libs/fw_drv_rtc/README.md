# fw_drv_rtc

Standalone, zero-dependency, pure-Zig RA8P1 Real-Time Clock (RTC), VBATT
backup-domain, and calendar/timezone driver library. Built for host-testable
mock register simulation and freestanding Cortex-M85 (`thumb-freestanding-eabihf`)
firmware targets.

## Hardware Contract (Rev 1.1)

- **Crystal:** Abracon `ABS07-LR-32.768KHZ-6-1-T` (6.0 pF load capacitance,
  2x 4.0 pF NP0 external capacitors) on `P215/L17` (`XCIN`) and `P214/L16` (`XCOUT`).
- **Backup Domain:** `+3V3_AON` (`VBATT` ball M16) preserving RTC counters,
  `SOMCR.SODRV`, and `VBTBKR[0..31]` across main rail power-off.
- **Oscillator Drive:** `SOMCR.SODRV = 0b10` (low-power mode 2), unlocked via
  `PRCR = 0xA501` and relocked via `PRCR = 0xA500`.
- **Register Bases:** RTC `0x4020_2000` (HUM Ch 26), System/CGC/VBATT
  `0x4001_E000` (HUM Ch 9 & Ch 12).

## Modules

- `src/bus.zig`: Zero-heap `RegBus`, `Clock`, and freestanding `MmioRegBus`.
- `src/mock.zig`: `MockRtcRegs`, `MockSyscRegs` (enforcing `PRCR` write
  protection, W0C flags, and `VBTBER.VBAE` gating), and `MockClock`.
- `src/calendar.zig`: Leap-year-accurate UTC <-> Unix epoch converter
  (`1970..2099`), Northern/Southern Hemisphere DST-safe local offset rules,
  ISO-8601 UTC/offset parser & formatter, E-Ink status bar (`HH:MM`, `12h`,
  `Thu, Dec 24`), and JEITA CP-3451 EXIF 2.32 (`YYYY:MM:DD HH:MM:SS`) helpers.
- `src/rtc.zig`: `Ra8Rtc` driver implementing `SOMCR.SODRV = 0b10` startup,
  `VBTBKR[0..4]` IEEE CRC-32 warm-start retention check, `VBTBPSR`/`VBTADSR`
  POR/tamper decode + W0C clear, rollover-tearing-safe BCD calendar I/O,
  `fw_os.PowerPolicy`-compatible deep-sleep alarm scheduling, and `RADJ`
  60s-fine (`0.51 ppm/step`, +/-32.0 ppm) / 10s-coarse (`3.05 ppm/step`,
  +/-192.3 ppm) drift-trim math.
- `src/root.zig`: Public module exports and end-to-end integration test.

## Build & Verification

```sh
zig fmt --check build.zig build.zig.zon src
zig build test --summary all
zig build freestanding-check
```
