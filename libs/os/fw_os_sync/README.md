# fw_os_sync

Standalone, zero-dependency, pure-Zig offline sync queue, Lamport-clock
conflict resolver, battery/thermal/audio-aware sync scheduler, OPDS 1.2
paginated catalog browser, CRC-32 `'FBK1'` user-data backup archive, strict
RFC 8259 KOSync JSON codec, and crash-safe CRC-32 delta WAL. Zero dynamic
allocation; host-testable and Cortex-M85 (`thumb-freestanding-eabihf`) safe.

## Modules

- `src/sync_queue.zig`: Bounded `SyncQueue(capacity)` storing KOSync progress
  deltas, reading-stats snapshots, bookmarks, highlights, and user notes inline
  with IEEE CRC-32 persistence (`"FWSQ"`), key coalescing (e.g. 50 offline page
  turns -> 1 delta), capped exponential retry backoff, and protected ring
  eviction that never discards unsynced user annotations.
- `src/conflict.zig`: Monotonic `LamportClock` with deterministic `device_id`
  tie-breaking, `resolveReadingPosition` (`keep_local`, `keep_remote`,
  `merge_union` flagging ambiguous cross-device jumps for an explicit user
  modal), and zero-heap `mergeAnnotations` guaranteeing unique highlights and
  notes from either replica are never silently dropped.
- `src/sync_scheduler.zig`: `SyncScheduler` gating network jobs by Wi-Fi state,
  battery level (defers bulk OPDS downloads below 20% unless charging), thermal
  tier (defers bulk on `warm_throttle`, blocks background on `hot`, blocks all
  on `critical_shutdown`), DSD512 audio playback protection, and Wi-Fi wake
  KOSync delta batching.
- `src/opds_catalog.zig`: Zero-heap OPDS 1.2 Atom feed parser & paginated
  `CatalogBrowser`, strict RFC 3986 search query encoder (blocking CRLF/control
  injection), acquisition MIME filter (`.epub`, `.cbz`, `.pdf`, `.flac`), and
  bounded `DownloadQueue(capacity)` with SD free-space guard & retry backoff.
- `src/backup_bundle.zig`: Zero-heap CRC-32 `'FBK1'` user-data backup/restore
  archive (`bookmarks`, `highlights`, `reading_stats`, `eq_presets`,
  `display_prefs`, `power_prefs`) with defense-in-depth secret/token/PSK/PIN
  exclusion on both archive write and restore read.
- `src/kosync_codec.zig`: Zero-heap strict RFC 8259 KOReader `/syncs/progress`
  JSON parser/formatter using float-free `0..1_000_000` ppm percentage math,
  32-hex MD5 document validation, clamping, and CR/LF/duplicate-key rejection.
- `src/sync_journal.zig`: Crash-safe CRC-32 delta WAL (`"FSWL"` / `"WLDR"`)
  with tombstones, compaction preserving Lamport monotonicity, and torn-write
  tail recovery.
- `src/root.zig`: Public exports and end-to-end integration tests.

## Build & Verification

```sh
zig fmt --check build.zig build.zig.zon src
zig build test --summary all
zig build freestanding-check
```
