# fw_drv_comms

Standalone, zero-dependency, pure-Zig freestanding communications and storage
driver library for RA8 handhelds. All hardware boundaries arrive as injected
vtables (`LinkTransport`, `GpioPin`, `Clock`, `BlockIo`, `Transport`) so every
state machine compiles cleanly on both host tests and Cortex-M85 freestanding.

## Modules

- **`src/bus.zig`:** Zero-heap hardware vtables and deterministic host mocks.
- **`src/esp32_c6.zig`:** `ESP32-C6` Wi-Fi bridge driver -- rail/reset
  sequencing, strict WPA2/WPA3 credential & AT-injection validation, RSSI-sorted
  scanning, connect/disconnect/RSSI polling, DTIM/modem-sleep modes, TLS socket
  FSM (`asHttpTransport()`), and timeout hardware-reset recovery.
- **`src/http_client.zig`:** Zero-heap HTTP/1.1 + RFC 9112 chunked streaming
  client over `Transport` (OPDS 1.2 Atom feeds, KOSync JSON, OTA `Range`
  downloads), redirect follower with cross-host `Authorization` stripping, and
  strict CL+TE smuggling & header-injection refusals.
- **`src/sdhi.zig`:** Zero-heap `SDHI` block-device driver -- 128-bit SD v1.0 /
  v2.0 CID & CSD decoders, fixed-capacity LRU dirty-block write-back cache, and
  safe hot-eject error latch requiring explicit remount.

## Building & Testing

```sh
zig build test
zig build freestanding-check
zig fmt --check build.zig src tests
```
