# fw_drv_comms

Standalone, zero-dependency, pure-Zig freestanding communications and storage
driver library for RA8 handhelds. All hardware boundaries arrive as injected
vtables (`LinkTransport`, `GpioPin`, `Clock`, `BlockIo`, `Transport`,
`TlsPinVerifier`) so every state machine compiles cleanly on both host tests
and Cortex-M85 freestanding.

## Modules

- **`src/bus.zig`:** Zero-heap hardware vtables and deterministic host mocks.
- **`src/esp32_c6.zig`:** `ESP32-C6` Wi-Fi bridge driver -- rail/reset
  sequencing, strict WPA2/WPA3 credential & AT-injection validation, RSSI-sorted
  scanning, connect/disconnect/RSSI polling, backoff-governed reconnects,
  DTIM/modem-sleep modes, pinned TLS socket FSM (`openPinnedTlsSocket`,
  `asHttpTransport`), and timeout hardware-reset recovery.
- **`src/wifi_policy.zig`:** Overflow-safe exponential `ReconnectBackoff` with
  deterministic jitter and flapping-AP `stable_reset_ms` guard, plus
  `CaptivePortalFsm` (`204`/`200` token/`3xx` redirect/`511`/HTML splash
  classification and background sync gating).
- **`src/http_client.zig`:** Zero-heap HTTP/1.1 + strict RFC 9112 chunked
  streaming client over `Transport` (OPDS 1.2 Atom feeds, KOSync JSON, OTA
  `Range` downloads), keep-alive connection-reuse tracking (`Connection: close`
  & HTTP/1.0), conditional `If-None-Match` / `304 Not Modified` ETag caching
  with RFC 9110 weak/strong ETag comparison, redirect follower with cross-host
  `Authorization` stripping, OPDS TLS-pinning hook, and strict smuggling/trailer
  refusals.
- **`src/tls_pin.zig`:** Zero-heap OPDS TLS SPKI/certificate SHA-256 `PinStore`
  and `TlsPinVerifier` hook with primary + backup rotation pins, RFC 6125
  single-label wildcard matching, and constant-time digest comparison.
- **`src/sdhi.zig`:** Zero-heap `SDHI` block-device driver -- 128-bit SD v1.0 /
  v2.0 CID & CSD decoders, fixed-capacity LRU dirty-block write-back cache, and
  safe hot-eject error latch requiring explicit remount.
- **`src/lan_server.zig`:** Zero-heap HTTP/1.1 local book-drop server with
  constant-time 6-digit PIN auth & lockout, strict filename/extension validation,
  and bounded streaming uploads with incremental SHA-256 verification.
- **`src/fat32.zig`:** Zero-heap FAT32 MBR/BPB parser, cycle-safe FAT cluster
  walker, VFAT LFN + 8.3 directory walker, and streaming `Fat32File` reader over
  `bus.BlockIo`.
- **`src/fat32_atomic.zig`:** Zero-heap `AtomicFileWriter` staging multi-cluster
  writes into `~TMPxxxx.TMP`, enforcing `syncHardware` write barriers + full
  read-back & expected IEEE CRC-32 verification before single-sector atomic
  rename/replace commit, rollback on fault/mismatch, and orphan temp cleanup.

## Building & Testing

```sh
zig build test
zig build freestanding-check
zig fmt --check build.zig src tests
```
