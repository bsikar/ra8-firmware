# fw_sync

Zero-heap OPDS 1.2, Calibre/Kavita/Komga, LAN book-drop, and KOSync client
library (`RA8FW-1787..1793`). See [`libs/README.md`](../README.md) for
build/test conventions and
[`docs/READER_FORMATS.md`](../../docs/READER_FORMATS.md) for reader integration.

## Modules

- `src/traits.zig` -- Pluggable `Transport`, `Connection`, `StorageSink`, `LibraryStore`, `Clock`, and `AuthConfig` vtables.
- `src/http.zig` -- Zero-heap HTTP/1.1 client, RFC 3986 URL parser/resolver, Base64/percent-encoding, header-injection guard, streaming `Content-Length` + chunked reader.
- `src/opds.zig`, `src/opds_client.zig` -- Atom/OPDS 1.2 XML feed parser and Calibre/Kavita/Komga acquisition client streaming to `StorageSink`.
- `src/downloader.zig` -- Resumable HTTP `Range` downloader with incremental SHA-256, `ETag` detection, redirects, and backoff recovery.
- `src/lan_server.zig` -- Embedded LAN Web-UI book-drop HTTP/1.1 server (HTML5 UI, JSON API, streaming `multipart/form-data` uploads).
- `src/kosync.zig` -- Bi-directional KOSync reading-progress/bookmark sync over HTTPS (`require_tls = true` by default).
