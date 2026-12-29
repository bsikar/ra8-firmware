# fw_wifi -- `fw_wifi` vs `fw_c6link`

Radio-agnostic Wi-Fi station facade over an `fw_wifi_backend_t` vtable (see
[`libs/README.md`](../../README.md)):

| | `fw_wifi` | `fw_c6link` |
|---|---|---|
| Owns | Station state machine (`down`..`ip_bound`), join timeout, caller-supplied IP-lease step (`fw_wifi_wait_ip()`) | ESP32-C6 wire framing, TLV envelope, protobuf RPC, transaction pump |
| Knows about C6 | No (vtable only; `fw_wifi_c6link_setup()` binds C6) | Entirely |

Use `fw_wifi` for ordinary station join flows; call
[`libs/net/fw_c6link`](../fw_c6link/README.md) directly only for C6-specific
capabilities outside the vtable. The app still binds the physical SPI transport
via `libs/net/ra8_c6proto/`.
