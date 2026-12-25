# fw_os_diagnostics

Zero-dependency, freestanding-compatible pure-Zig hardware bringup,
manufacturing test suite, burn-in soak runner, `'MFG1'` certificate,
black-box flight recorder, thermal/rail telemetry, and boot-metrics library
for Cortex-M85 / Cortex-M33 RA8 firmware and deterministic host testing.

## Modules

- **`suite.zig`** -- Ordered 10-stage non-destructive hardware bringup and
  manufacturing POST runner (`power_rails`, `charger_fuel_gauge`, `usb_pd`,
  `thermal`, `audio_post`, `epd_vcom`, `sensors`, `comms`, `camera`, `rtc`).
  Enforces power/thermal upstream abort gating and a strict HV-off safety
  invariant (`hv_remained_off`) across every executed stage, with reusable
  range validators for power rails, thermal zones, EPD VCOM, and 1g accel.
- **`telemetry_export.zig`** -- Zero-heap RFC 8259 JSON report formatter
  (`formatSuiteJson`), `1072x1448` E-Ink bringup screen formatter
  (`formatEinkReport`), compact single-line UART/RTT summary formatter, and
  64-byte IEEE CRC-32 `'MFG1'` manufacturing certificate binary codec
  (`MfgCertificate`).
- **`burnin.zig`** -- Deterministic zero-heap hardware soak / burn-in runner
  (`BurnInRunner`) with thermal ceiling, low-battery brownout cutoff, HV safety
  guard, transient-fault budget, optional SDRAM/EPD/audio stress hooks, and
  per-stage failure counters feeding directly into `'MFG1'` certification.
- **`flight_recorder.zig`** -- Zero-heap black-box event ring (`FlightRecorder`)
  capturing power, thermal, audio fault, EPD refresh, sensor, Wi-Fi, and system
  events with strictly monotonic timestamps, dedup storm protection, and a
  `'FLR1'` IEEE CRC-32 binary snapshot codec.
- **`support_bundle.zig`** -- Zero-heap RFC 8259 JSON support-bundle exporter
  combining `'MFG1'` cert, crash summary, POST summary, and flight-recorder tail
  with strict single-pass PII/secret scrubbing (tokens, PSKs, SSIDs, emails,
  IPv4, MACs, and home-directory usernames).
- **`thermal_telemetry.zig`** -- Zero-heap multi-zone thermal trend ring
  (`ZoneTrendRing`), pure-integer OLS slope predictor (`slopeMcPerMinute`,
  `predictTempMc`, `secondsUntilLimit`), fanless skin-temp throttle budget
  tracker (`SkinThrottleTracker`), and multi-rail droop/brownout histogram
  (`RailDroopHistogram`).
- **`boot_metrics.zig`** -- Monotonic boot-stage timing ledger
  (`BootTimingLedger`), 56-byte IEEE CRC-32 `'BMR1'` reset-reason NVM counters
  with Safe Mode streak detection (`ResetReasonCounters`), and watchdog-margin
  health scorer (`WatchdogMarginScorer`).

## Build & Verification

```sh
zig fmt --check .
zig build test
zig build freestanding-check
```
