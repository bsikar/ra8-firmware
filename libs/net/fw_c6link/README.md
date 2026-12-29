# fw_c6link

Single portable boundary between firmware and the ESP32-C6 co-processor.
Above this package there is no protobuf, TLV envelope, payload header,
checksum, or SPI -- only open, poll, 802.3 Ethernet send, and Wi-Fi events.
The RA8 SPI/GPIO wire transport is bound by the caller via `libs/net/ra8_c6proto/`
(or `tests/mocks/src/ra8_c6_model.zig` on host). See
[`libs/README.md`](../../README.md) for repo build/test conventions.

<img src="../../../docs/diagrams/networking.svg" alt="Networking coupling map showing fw_c6link and ra8_c6proto as the radio boundary" width="100%">

## Design Notes

- **RA8-native types:** Wire frames are protobuf messages with named fields,
  not raw ESP-IDF structs, so `fw_c6link` exposes small domain types (SSID,
  passphrase, MAC, AP record, event kinds) rather than mirroring ESP-IDF.
- **Zero heap:** Codec scratch uses a caller-supplied fixed bump buffer reset
  after every message (NASA P10 Rule 3).
- **Co-processor protocol quirks:**
  - `Event_ESPInit` surfaces as `EventKind.boot` (`c.event_boot`).
  - `esp-hosted-mcu` 2.12.11 sends `ESP_PRIV_IF` / `ESP_PRIV_EVENT_INIT` with a
    non-zero `if_num` checksummed as zero; only that exact boot frame shape is
    tolerated.
  - Idle filler frames legitimately carry `offset = 0` and are classified
    separately rather than rejected as malformed.

## Bench Traffic Capture

Wrap the bound transport with `fw_c6link_capture_bind` to log `c6cap` frames
over the debug console, then convert saved logs into fixtures with
`libs/net/fw_c6link/scripts/c6cap_to_bin.py` (unit tests:
`python3 libs/net/fw_c6link/scripts/test_c6cap_to_bin.py`). Verify scan fixtures
contain only the bench soft-AP before committing.
