# Espresso RA8D2 Cortex-M33 Safety Core (`RA8FW-2083`)

Zero-heap, deterministic pure-Zig control and safety firmware targeting the
**RA8D2 Cortex-M33 (250 MHz)** secondary core, physically isolated from the
Cortex-M85 UI and network core.

## Module Map

- `src/ac_zero_cross.zig`: `H11AA1` 120 Hz zero-cross ISR debouncer & mains-loss
  detector, full-cycle Bresenham boiler SSR/TRIAC modulator (zero DC bias),
  full-cycle Bresenham ULKA EX5 PSM (`MOC3052M`), 3-way solenoid interlock, and
  optional config-driven 24 V BLDC PWM + tachometer stall monitor.
- `src/sensors.zig`: `MAX31865` SPI PT1000 Class A RTD driver (IEC 60751
  Callendar-Van Dusen quadratic + open/short/OOR/SPI fault classification) and
  `ADC_B` ratiometric 0-16 bar pressure transducer 3-sample median + EMA filter.
- `src/switches.zig`: Dry-contact Brew/Steam/Power rocker debouncer enforcing
  **IEC 60335-1 OFF->ON edge-arming** at cold boot and every Standby wake.
- `src/pid.zig`: Discrete boiler thermal PID (derivative-on-measurement,
  conditional anti-windup, pump-coupled inlet-water enthalpy feedforward),
  closed-loop pressure controller, 4 curated v1 profiles, DreamSteam target,
  and UI-independent House Default (`93.0 C / 9.0 bar`) fallback.
- `src/safety.zig`: Latched `FaultFlags`, 60 s hard shot timeout, thermal-slope
  `dT/dt` dry-fire and stuck-TRIAC runaway detector, non-fatal M85 heartbeat
  monitor, and `POEG` + `IWDT` + `fw_wdt_supervisor` rail driving external
  `TPS3823` `HV_EN`.
- `src/rtc_schedule.zig`: Local `RA8D2` `VBATT` Hardware RTC (`32.768 kHz`)
  7-day wake-on-schedule with IEEE CRC32 MRAM persistence, Standby (`<0.5 W`,
  16 A mechanical safety relay OPEN), and 45-60 min auto-sleep timeout.
- `src/ipc.zig`: Seqlock-protected shared-SRAM `ESP1` mailbox (`0x2210_0000`,
  152 bytes, zero implicit padding) for 20 Hz telemetry, profile/schedule/RTC
  commands, and fault events.
- `src/ra8d2_hw.zig`: RA8D2 MMIO register helpers (citing
  `docs/reference/ra8d2-hardware-user-manual.pdf`, R01UH1065EJ) and zero-heap
  `HardwareOps` injection interface for bare-metal, SIL, and host testing.
- `src/root.zig`: Integrated `EspressoM33Controller` state machine and E2E
  fault-injection unit tests.

## Verification

Run host tests and freestanding Cortex-M33 compilation check on an Azure VM:

```sh
cd apps/espresso/fw_m33
zig fmt --check .
zig build test
zig build freestanding-check
```
