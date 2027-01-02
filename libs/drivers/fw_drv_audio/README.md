# fw_drv_audio

Zero-dependency, freestanding-compatible Zig audio IC driver library for
Cortex-M85 / Cortex-M33 firmware and deterministic mock-bus host testing.

## Modules

- **`bus.zig`** -- Zero-heap vtable hardware traits (`I2cBus`, `UartBus`,
  `GpioPin`, `Clock`) and bounded register/UART helpers.
- **`mock.zig`** -- Freestanding-safe mock bus fixtures (`MockI2cBus`,
  `MockUartBus`, `MockGpioPin`, `MockClock`, `EventLog`) for chronological
  sequencing and fault-injection tests.
- **`es9039q2m.zig` & `es9039q2m_dsp.zig`** -- ESS ES9039Q2M stereo DAC (`0x48`
  / `0x49`): chip ID verification, soft-reset, PCM up to 768 kHz, native DSD512
  and DoP up to DSD256, all 8 digital filter presets with metadata and verified
  muted switching, 0.5 dB stepped volume ramp and mute, per-stage H2/H3 THD
  compensation with clamping and CRC-32 NVM persistence, and click-free
  PCM/DoP/DSD-Native mode switching with lock verification.
- **`tlv320adc5120.zig` & `ctia_detect.zig`** -- TI TLV320ADC5120 dual-channel
  audio ADC (`0x4E`): on-board differential MEMS mic (Ch1) + 3.5 mm CTIA TRRS
  headset mic (Ch2), MICBIAS and inline headset/button detection, 8..768 kHz
  sample rates, 0..42 dB PGA gain, HPF presets, per-channel mute, sleep/wake,
  Android-spec CTIA 3/4-button resistor-ladder impedance detector
  (short/long/double press debounce), and Rev 1.1 passive wet-jack moisture
  guard locking out MICBIAS on liquid contamination.
- **`fsc_bt1058.zig` & `bt_controller.zig`** -- Feasycom FSC-BT1058 Bluetooth
  5.3 audio sink UART AT driver and high-level controller: datasheet
  `BT_SYS_CTRL` >= 100 ms power-on sequencing, pairing, A2DP/HFP/AVRCP state
  machines, LDAC / aptX Lossless / aptX Adaptive / aptX HD / aptX / AAC / SBC /
  LC3 codec mask and LDAC quality AT control, safe AT-injection-checked device
  naming, AVRCP absolute volume, exponential reconnect backoff, and a bounded
  zero-heap AT line parser with overflow recovery.
- **`xu316_usb.zig`** -- XMOS XU316 USB audio bridge (`0x42`) control/status
  driver: UAC2 format/rate negotiation, 45.1584 / 49.152 MHz MCLK family
  selection (`XU_CLK_SEL`), and ordered USB-DAC mode handoff coordinated with
  `USB2512B` hub reset (`USB_HUB_RESET_N`).
- **`amp_relays.zig`** -- Safety-critical break-before-make relay and amplifier
  rail controller for Omron `K404`/`K405` (`3.5 mm` SE / `4.4 mm` BAL),
  Portable (`2x OPA1622`, `+/-5.0V` quiet rails), and Desktop (`2x OPA1656 + 8x
  BUF634A`, `+/-8.5V` low-Z / `+/-12.0V` high-Z) stages. Enforces mute-before-switch,
  HV capacitor discharge delays, high-voltage rail lockout on SE earbuds,
  USB-PD / moisture / jack-detect interlocks, thermal foldback, and latched
  safe-off on hardware DC/OCP or thermal faults.
- **`amp_protection.zig`** -- Analog-stage thermal, over-current, short-circuit,
  and DC-offset protection FSM for Portable and Desktop stages with hysteresis
  foldback, cooldown auto-recovery, and a 3-trip lockout latch.
- **`calibration.zig`** -- Per-unit L/R channel balance trim, microvolt DC-offset
  trim, SE IEM attenuation safety floor, `16..600 Ohm` headphone impedance-gain
  profiles, and a 24-byte `'ACAL'` IEEE CRC-32 NVM codec.
- **`telemetry.zig`** -- Unified live `AudioTelemetry` snapshot capture and
  zero-heap single-line summary and JSON formatters.
- **`usb_uac2.zig`** -- XMOS XU316 UAC2 asynchronous 16.16 feedback bridge with
  anti-windup PI DMA drift control, host rate (`44.1..768 kHz` / DoP /
  DSD64..DSD512) and 0.5 dB volume/mute sync to `ES9039Q2M`, and exclusive
  USB-DAC ownership lock.
- **`self_test.zig`** -- Zero-heap audio subsystem POST probing `ES9039Q2M`
  (`0x48`), `TLV320ADC5120` (`0x4E`), HV-off dry relay continuity, wet-jack ADC
  sanity, `FSC-BT1058` UART AT echo, and `XU316` heartbeat into a compact
  `PostReport` bitmask and summary string.
- **`biquad_eq.zig`** -- Pure-integer Q2.30 fixed-point 10-band parametric
  biquad EQ (Jury pole-stability guard, automatic boost headroom attenuation,
  zero runtime `libm` / floats) and ReplayGain preamp with peak-safe scaling and
  feed-forward soft limiter.
- **`transition_ramp.zig`** -- Click-free Q1.31 S-curve/linear volume and mute
  ramps (`GainRamp`), bounded zero-crossing `MuteGate`, and `RateTransitionFsm`
  guaranteeing exact digital silence before `ES9039Q2M` rate/DSD/filter swaps.

## Build & Verification

```sh
zig fmt --check .
zig build test
zig build -Dtarget=thumb-freestanding-eabi -Dcpu=cortex_m85
zig build -Dtarget=thumb-freestanding-eabi -Dcpu=cortex_m33
```
