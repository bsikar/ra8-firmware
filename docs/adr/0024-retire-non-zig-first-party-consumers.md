# ADR-0024: Retire Non-Zig First-Party Consumers (Rust, Go, Objective-C)

## Status

Accepted -- 2026-12-14 (`RA8FW-1517`).

## Context

Alongside first-party C/C++, the repository accrued ~4.8k lines of non-Zig
first-party consumers across three additional languages:

- **Rust (~3.4k lines):** `examples/ek_ra8d2/hw_validated/hil/ra8_box_pair_rs`
  (paired HIL example alongside `ra8_box_pair_zig`), cross-language ABI
  fixtures (`tests/rust_abi_fixture`, `tests/zig_abi_fixture`,
  `tests/abi_chain_fixture`, `tests/zig_abi_pairs`), and host tools
  (`apps/host/firmware_fingerprint`, `firmware_pipeline`, `firmware_report`).
- **Go (~0.9k lines):** `apps/host/cbz2jof/go` (`cbz2jof` host converter).
- **Objective-C (~0.5k lines):** `tools/rabook_viewer/src/ra8_viewer_view.m`
  (macOS AppKit/Metal viewer shim).

Maintaining Rust/Cargo, Go, and Objective-C toolchains plus multi-language ABI
harnesses works against the Zig-only toolchain and language ledger goals
(`RA8FW-1432`, `RA8FW-1561`).

## Decision

1. **Rust firmware & ABI fixtures:** Delete `ra8_box_pair_rs` (superseded by
   `ra8_box_pair_zig`), `tests/zig_build_graph/rust_apps.zig`, and the
   cross-language ABI fixtures (`tests/rust_abi_fixture`,
   `tests/zig_abi_fixture`, `tests/abi_chain_fixture`, `tests/zig_abi_pairs`)
   under `RA8FW-1511` and `RA8FW-1577`.
2. **Rust host tools:** Retire or port `apps/host/firmware_fingerprint`,
   `firmware_pipeline`, and `firmware_report` to Zig so Cargo is no longer
   required in CI or dev setups.
3. **Go (`apps/host/cbz2jof/go`):** Port to pure Zig and remove the Go module
   (`RA8FW-1583`).
4. **Objective-C (`tools/rabook_viewer/src/ra8_viewer_view.m`):** Port to Zig
   or retire the Objective-C shim so `tools/rabook_viewer` carries zero `.m`
   files (`RA8FW-1584`).

## Consequences

- Removes Rust/Cargo, Go, and Objective-C compiler dependencies from host and
  target CI workflows.
- Simplifies `check_language_ledger.py` toward a pure-Zig codebase.

## References

- `RA8FW-1517`, `RA8FW-1511`, `RA8FW-1577`, `RA8FW-1583`, `RA8FW-1584`, `RA8FW-1432`
