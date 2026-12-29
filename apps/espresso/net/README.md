# Espresso RA8D2 M85 Networking, Home Assistant & Dual-Chip OTA (`RA8FW-2086`)

Pure-Zig freestanding networking services running on `RA8D2` Cortex-M85 over
`ESP32-C6` (`ra8_c6proto` / `ra8_tcpip`) with zero heap allocation:

- **HTTP/1.1 Server + Local Web SPA (`web_server.zig`, `web_ui_html.zig`):**
  Built on `ra8_tcpip.http1_server` and `ra8_tcpip.websocket`. Serves a local
  SPA (`GET /`), profile JSON editor/import/export, 7-day wake schedule + POSIX
  TZ editor, machine command endpoint, 10-20 Hz live WebSocket telemetry
  (`/ws/telemetry`), and dual-chip OTA upload endpoints.
- **Home Assistant MQTT Auto-Discovery (`ha_mqtt.zig`):**
  Built on `ra8_tcpip.mqtt`. Publishes retained discovery configs for
  `switch.espresso_power`, `switch.espresso_vacation`,
  `sensor.espresso_boiler_temp`, `number.espresso_target_temp`,
  `sensor.espresso_shot_state`, and `binary_sensor.espresso_fault`, with LWT
  availability, remote command parsing, and immediate dry-fire/sensor fault
  alert pushes.
- **NTP -> `VBATT` RTC Sync (`ntp_sync.zig`):**
  Built on `ra8_tcpip.sntp`. Parses POSIX TZ/DST strings, validates SNTP
  samples, resolves next scheduled wake across DST boundaries, and packs a
  CRC32-protected `MramRtcSyncRecord` for M33 `VBATT` RTC persistence so wakes
  survive Wi-Fi outages.
- **Dual-Chip Full OTA (`ota_manager.zig`):**
  - `Ra8OtaManager`: `fw_ota`-aligned MRAM A/B bank staging with SHA-256 +
    signature verification, anti-rollback version floor, bank swap, and
    dual-core (M85 + M33) post-boot self-test confirmation with automatic
    rollback on bad image or failed health check.
  - `C6CoprocessorOta`: In-system `ESP32-C6` co-processor chunked OTA with
    per-chunk CRC32, version verification, and hardware recovery-mode fallback.

## Build & Verify

```sh
cd apps/espresso/net
zig build test
zig build check-freestanding
```
