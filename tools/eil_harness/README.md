# `tools/eil_harness` (`ra8_eil`) -- Isolated In-Process EIL Engine (RFC 0002 Rev 2)

Standalone Zig `0.17.0` sub-package holding the sole `ra8_emulator` pin for `ra8-firmware`:

- **Zero ARM/host cache tax:** `zig build arm`, `zig build test`, and `star-hil` never fetch or compile `ra8_emulator` or `zig_mcp`.
- **Mixed-optimize build graph:** `-Demu-optimize=ReleaseFast` by default (`ReleaseSafe` on `--test-only` & nightlies), harness assertions in `ReleaseSafe`, `-Dcpu=baseline` for cross-VM cache portability.
- **Comptime diamond pointer identity guard:** Asserts `@import("ra8_target_model") == @import("ra8").session.target_model.raw` and `@import("fw_rpc") == @import("ra8").rpc.wire`.
- **OS-isolated Supervisor + Persistent `N`-Worker Pool (`ra8_eil --worker`):** Framed `fw_rpc.frame` pipe IPC, LPT scheduling via `.eil-timings.json`, Linux `RLIMIT_AS` / Windows Job Object memory caps, stderr ring buffer, and `SIGABRT` -> 250 ms -> `SIGKILL` watchdog with automatic worker respawn.
- **Same-ELF CoW fault fan-out:** Clean baseline `EIL == HIL` run first, then `GuestSnapshot` checkpoint capture and sub-millisecond `restore()` fan-out for `.eil.fault_scenarios`.
- **Two-pass deterministic forensics:** Pass 1 fast path (`history_frames = 0`); Pass 2 failure-only re-run (`<= 10 MiB`/case, max 5/job, 15s cap, flags `FLAKE`) emitting `bundle.ra8bundle`, `verdict.json`, `hardware_truth.json`, `uart.log`, `rtt.log`, `display_final.png`, `display_diff.png`, and `repro.ra8trace`.
- **CLI compatibility canary:** `zig build emu-cli-canary -Dbuild-cli=true` builds `ra8_emulator` from the exact same `build.zig.zon` pin.

## Local Multi-Repo Dev (`--fork`)

```bash
cd tools/eil_harness
zig build test --fork=/path/to/ra8-emulator --fork=/path/to/fw-rpc --fork=/path/to/ra8-target-model
```
