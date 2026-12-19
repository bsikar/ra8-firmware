# `fw_sync` — OPDS 1.2, Calibre, LAN Book-Drop & KOSync

Pure freestanding-compatible Zig library (`RA8FW-1787..1793`) with zero heap allocation and zero C/libc dependencies.

## Subsystems

- `src/traits.zig` — Pluggable `Transport`, `Connection`, `StorageSink`, `LibraryStore`, `Clock`, and `AuthConfig` vtable traits.
- `src/http.zig` — Zero-heap HTTP/1.1 client, RFC 3986 URL parser & relative URL resolver, Base64/percent-encoding, header injection defense, and streaming `ResponseReader` (`Content-Length` + `Transfer-Encoding: chunked`).
- `src/opds.zig` (`RA8FW-1788`) — Pure-Zig Atom/OPDS 1.2 XML feed parser (navigation & acquisition feeds, pagination links, facets, OpenSearch 1.1 description & template expansion, cover/thumbnail links).
- `src/opds_client.zig` (`RA8FW-1789`) — Calibre Content Server (OPDS + native `/ajax/search` & `/ajax/books`), Kavita, Komga, and generic OPDS 1.2 client streaming acquisitions and covers to `StorageSink`.
- `src/downloader.zig` (`RA8FW-1790`) — Resumable chunked HTTP `Range` downloader with incremental SHA-256 verification, `ETag` change detection, redirect handling, and automatic disconnect/drop recovery with exponential backoff.
- `src/lan_server.zig` (`RA8FW-1791`) — Embedded LAN Web-UI book-drop & library manager HTTP/1.1 server handler (HTML5 UI, JSON library API, book deletion, streaming `multipart/form-data` uploads with filename sanitization and `Expect: 100-continue`).
- `src/kosync.zig` (`RA8FW-1792`) — Bi-directional reading-progress & bookmark sync client speaking the KOSync JSON REST protocol over HTTPS (`require_tls = true` by default).
- `tests/integration_test.zig` (`RA8FW-1793`) & `tests/mock_servers.zig` — End-to-end loopback/mock OPDS, Calibre, Kavita, Komga, LAN server, and KOSync integration tests exercising chunked resume & mid-stream drop recovery.
- `tests/freestanding_smoke.zig` — Freestanding Cortex-M85 (`thumb-freestanding-eabihf`, `.ReleaseSmall`) compilation gate.

## Verification

```bash
cd libs/fw_sync
zig fmt --check .
zig build test -j1
zig build freestanding-check -j1
```
