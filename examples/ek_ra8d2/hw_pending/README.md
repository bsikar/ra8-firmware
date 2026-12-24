# examples/ek_ra8d2/hw_pending/

Apps that compile and pass every CI gate but have not been confirmed working on
hardware end to end. Each app's own README carries its blocking reason and the
evidence gathered so far.

`just apps::build <appname>` builds any of them from the repo root. Promotion is a `git mv`
into [`../hw_validated/hil/`](../hw_validated/hil/) with a `hil.conf` beside
`examples/ek_ra8d2/hw_validated/hil/<app>/src/main.zig` once a live physical
EK-RA8D2 hardware probe passes; discovery is the filesystem, so nothing else
needs editing.

Two subdirectories group by lane rather than by subject: `c6/` needs the ESP32-C6
companion radio, and `manual/` needs a human at the board or a PC on the far end
of a cable. `common/` is shared app code, not an app.

## Bench Promotion Triage (30 apps)

- **No-new-HW, EIL-verified & `hil.conf`-ready for physical EK-RA8D2 HIL (18):**
  `blink_m33_hal`, `camera_io_stream_demo`, `cpu1_routed_irq`, `ereader_comic`,
  `ereader_manga`, `lowpower_holdpage`, `ota_ab_orchestration` (verified
  non-destructive: upper Code-MRAM `0x02080000`/`0x02082000` only, zero writes
  to `0x02E07600` Extra-MRAM/OTP), `ra8_io_sdhi_demo` (microSD),
  `ra8_io_swap_demo` (OSPI + RAM), `ra8_sdhi_card_demo` (microSD),
  `rpc_ring_dualcore`, `rtos_cpu1`, `secure_app_vault_demo`,
  `secure_boot_ns_hil`, `tz_rtos_demo`, `usb_role_flip` (J7<->J11 USB loop),
  `widget_keyboard_demo`, and `manual/usb_msc_sdcard` (microSD bring-up; host
  mount/write step stays manual).
- **No-new-HW, bench-only silicon analog self-test (1):** `adc_diag_tsn_demo`
  (builds cleanly with `hil.conf`; awaits live EK-RA8D2 ADC_B self-diag + TSN).
- **Genuinely blocked on missing external bench hardware or external peer (11):**
  `battery_monitor_demo` (MAX17048 fuel gauge), `epaper_refresh` (IT8951 panel),
  `gpt_edge_capture_count` (external signal/jumper), `i2c_peripheral_responder`
  (external I2C controller), `i3c_i2c_peripheral_demo` (external I2C controller,
  LED-only), `imu_lsm6dso_demo` (LSM6DSO Click), `lin_commander_hil` (LIN
  transceiver on Pmod1), `modem_at_demo` (cellular AT modem + SIM), `smbus_demo`
  (LSM6DSO Click), `tls_client` (Ethernet TLS peer + RSIP TRNG), and
  `manual/usb_printer_vendor` (PC USB host on J11; bring-up `hil.conf` EIL-verified).
