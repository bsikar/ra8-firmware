# fw_os_sync

Standalone, zero-dependency, pure-Zig offline sync queue, Lamport-clock
conflict resolver, and battery/thermal/audio-aware sync scheduler. Zero dynamic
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
- `src/root.zig`: Public exports and end-to-end integration test.

## Build & Verification

```sh
zig fmt --check build.zig build.zig.zon src
zig build test --summary all
zig build freestanding-check
```
