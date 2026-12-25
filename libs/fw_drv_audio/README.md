# fw_drv_audio

Zero-dependency, freestanding-compatible pure-Zig audio IC driver library for
Cortex-M85 / Cortex-M33 firmware and deterministic mock-bus host testing.

## Modules

- **`bus.zig`** — Zero-heap vtable hardware traits (`I2cBus`, `UartBus`,
  `GpioPin`, `Clock`) and bounded register/UART helpers.
- **`mock.zig`** — Freestanding-safe mock bus fixtures (`MockI2cBus`,
  `MockUartBus`, `MockGpioPin`, `MockClock`, `EventLog`) for chronological
  sequencing and fault-injection tests.
- **`es9039q2m.zig`** — ESS ES9039Q2M stereo DAC (`0x48` / `0x49`): chip ID
  verification, soft-reset, PCM up to 768 kHz, native DSD512 and DoP up to
  DSD256, 8 digital filter presets, 0.5 dB stepped volume ramp and mute, and
  per-channel C2/C3 THD compensation.
- **`tlv320adc5120.zig`** — TI TLV320ADC5120 dual-channel audio ADC (`0x4E`):
  on-board differential MEMS mic (Ch1) + 3.5 mm CTIA TRRS headset mic (Ch2),
  MICBIAS and inline headset/button detection, 8..768 kHz sample rates,
  0..42 dB PGA gain, HPF presets, per-channel mute, and sleep/wake.
- **`fsc_bt1058.zig`** — Feasycom FSC-BT1058 Bluetooth 5.3 audio sink UART AT
  driver: datasheet `BT_SYS_CTRL` >= 100 ms power-on sequencing, pairing,
  A2DP/HFP/AVRCP state machines, LDAC / aptX Lossless / aptX Adaptive /
  aptX HD / aptX / AAC / SBC / LC3 codec reporting, and a bounded zero-heap AT
  line parser with overflow recovery.
- **`xu316_usb.zig`** — XMOS XU316 USB audio bridge (`0x42`) control/status
  driver: UAC2 format/rate negotiation, 45.1584 / 49.152 MHz MCLK family
  selection (`XU_CLK_SEL`), and ordered USB-DAC mode handoff coordinated with
  `USB2512B` hub reset (`USB_HUB_RESET_N`).
- **`amp_relays.zig`** — Safety-critical break-before-make relay and amplifier
  rail controller for Omron `K404`/`K405` (`3.5 mm` SE / `4.4 mm` BAL),
  Portable (`2x OPA1622`, `±5.0V` quiet rails), and Desktop (`2x OPA1656 + 8x
  BUF634A`, `±8.5V` low-Z / `±12.0V` high-Z) stages. Enforces mute-before-switch,
  HV capacitor discharge delays, high-voltage rail lockout on SE earbuds,
  USB-PD / moisture / jack-detect interlocks, thermal foldback, and latched
  safe-off on hardware DC/OCP or thermal faults.

## Build & Verification

```sh
zig fmt --check .
zig build test
zig build -Dtarget=thumb-freestanding-eabi -Dcpu=cortex_m85
zig build -Dtarget=thumb-freestanding-eabi -Dcpu=cortex_m33
```
