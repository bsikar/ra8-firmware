# ADR-0027: Portable Library Prefix (`fw_`) and In-Tree Boundary

## Status

Accepted -- 2026-12-14 (`RA8FW-974`, resolving archived `ADR-0018` / `RA8FW-618` slice 4).

## Context

In Zig (`build.zig` + `build.zig.zon`), package module imports (`@import(...)`) are
decoupled from repository layout, and the repository's pure-Zig architecture uses
explicit package boundaries across 97 first-party libraries (80 under `libs/`,
17 under `apps/shared_libs/`):

- **23 RA8 silicon/board-coupled libraries** (`ra8_hal`, `ra8_nsc`, `ra8_mpu`,
  `ra8_tz_secure_boot`, `ra8_target_model`, 4 `ra8_board_*` BSPs, 9 `if_ra8_*`
  per-chip interface implementations, `ra8_display_pal`, `ra8_usb_pal`,
  `ra8_dfu`, `ra8_dfu_device`, `ra8_io`) depend directly on Renesas RA8 MMIO,
  TrustZone/CMSE, or physical board pinouts.
- **74 chip-agnostic portable libraries** (including `libs/core/if` and
  `libs/core/if_stub`, 6 `port-through-interface` libraries `fw_audio`,
  `fw_camera`, `fw_camera_io`, `fw_ftl`, `fw_lsm6dso`, `fw_ov5640` pending
  the `libs/core/if` seam move, and the pure-Zig SOUP replacements) have no inherent
  silicon coupling, yet many carry misleading `ra8_` or redundant `ra8_zig_`
  prefixes alongside unprefixed `apps/shared_libs/` packages.

Archived `ADR-0018` (`RA8FW-618` slice 4) evaluated three options:
1. Keep `ra8_` everywhere (leaving portable packages mislabeled).
2. Rename the portable set uniformly to `fw_` without compatibility aliases.
3. Add neutral alias wrappers around `ra8_` symbols (doubling maintenance and
   gate surface while preserving the misleading prefix).

## Decision

1. **Adopt Option 2 (`fw_` uniform prefix):** All 74 portable libraries adopt
   the uniform `fw_` prefix for directories, `build.zig.zon` package names,
   Zig module names, and public symbol prefixes (dropping `ra8_` and redundant
   `ra8_zig_`), except `libs/core/if` and `libs/core/if_stub` which remain as-is and
   already establish chip-neutral `fw_if_*` / `fw_os` naming.
2. **Reserve `ra8_*` / `if_ra8_*` for RA8-coupled code:** Only the 23
   RA8-coupled libraries retain `ra8_*` or `if_ra8_*`. Implementations for
   other MCUs follow `if_<chip>_*`.
3. **No compatibility aliases:** No dual-prefix wrapper headers, compatibility
   shim packages, or re-exported `ra8_*` aliases are permitted once a library
   moves to `fw_*`.
4. **Strictly in-tree inside `bsikar/ra8-firmware`:** All libraries remain
   in-tree inside `bsikar/ra8-firmware`, wired via local `build.zig.zon` path
   dependencies. Extracting portable families into separate standalone GitHub
   repositories is deferred as a future idea only, with no active extraction
   ticket or external `build.zig.zon` URL cutover.
5. **Machine enforcement and execution sequencing:**
   - `scripts/checks/check_portability_gate.py` enforces the two-tier boundary (`portable` vs
     `RA8-only` / `port-through-interface`), blocks `ra8_*` / vendor SDK imports
     from portable code, and rejects compatibility alias re-exports.
   - Prerequisite seam moves and duplicate core/facade consolidations run
     under `RA8FW-1641`, and the atomic/bottom-up `ra8_* -> fw_*` rename sweep
     executes cleanly under `RA8FW-301` after the active Zig-only merge train
     drains.

## Consequences

- Every directory, package name, `@import(...)`, and symbol prefix states its
  portability tier honestly: `fw_*` (plus `if`/`if_stub`) is chip-agnostic,
  `ra8_*` / `if_ra8_*` is Renesas RA8-specific.
- Refusing compatibility aliases keeps one canonical symbol and import name
  per library and avoids dual maintenance during `RA8FW-301`.
- Consumers in sibling tools such as `bsikar/ra8-emulator` (which pins
  `fw_widget` via commit hash) only update when intentionally bumping their
  pinned revision after `RA8FW-301` lands.

## References

- `RA8FW-974`, `RA8FW-301`, `RA8FW-618`, `RA8FW-1641`
- [`libs/README.md`](../../libs/README.md)
- [`scripts/checks/check_portability_gate.py`](../../scripts/checks/check_portability_gate.py)
