# ADR-0026: Permanent Non-Zig File Allowlist Policy

## Status

Accepted -- 2026-12-14 (`RA8FW-1519`).

## Context

`scripts/checks/check_language_ledger.py` enforces a shrinks-only allowlist
(`config/first_party_language_allowlist.txt`) over tracked first-party `.c`,
`.cc`, `.cpp`, `.cxx`, `.h`, `.hh`, `.hpp`, `.hxx`, `.rs`, `.go`, `.m`, `.mm`,
and `.swift` files under `RA8FW-1432`. A permanent policy is required to state
which non-Zig artifacts remain permitted in the repository once the migration
completes.

## Decision

1. **Zero un-exempted C/C++/H/Rust/Go/Obj-C:** First-party firmware, libraries,
   board support, host apps, host tools, and host tests must be written in Zig
   (`.zig`). Once ported/retired, `config/first_party_language_allowlist.txt`
   shrinks to zero entries for un-exempted sources.
2. **Permitted assembly (`.S`, `.s`) and linker scripts (`.ld`):** Low-level
   startup/exception/CMSE assembly trampolines and GNU linker memory-map scripts
   are permanently permitted where target ABI or section layout requires them.
3. **Permitted offline Python tooling (`.py`):** Offline asset generators, model
   converters (e.g., `tools/vela`, `tools/marian_conv`), CI orchestration, and
   static verification gates are permitted in Python, pinned by
   `pyproject.toml` + `uv.lock`, and held to byte-identical deterministic
   output checks via `scripts/checks/check_regen_drift.sh`. Generated firmware
   assets must be committed as binary or Zig files consumed via `@embedFile`,
   not generated `.c`/`.h` arrays.
4. **External SOUP and config headers:** Upstream C/C++ SOUP fetched via
   `build.zig.zon` (or temporarily under `apps/shared_libs/third_party/`) is
   tracked in `docs/sbom/ra8-firmware.cdx.json` and `docs/SOUP/`. Minimal
   SOUP configuration headers (such as `tx_user.h`) are permitted only while
   the corresponding external C SOUP remains active and must be deleted when
   that SOUP is retired.

## Consequences

- Gives `check_language_ledger.py` and `check_regen_drift.sh` clear, auditable
  boundaries separating first-party Zig code from assembly, linker scripts,
  locked Python asset tooling, and active SOUP boundaries.

## References

- `RA8FW-1519`, `RA8FW-1432`, `RA8FW-1561`, `RA8FW-1602`
- [`scripts/checks/check_language_ledger.py`](../../scripts/checks/check_language_ledger.py)
- [`scripts/checks/check_regen_drift.sh`](../../scripts/checks/check_regen_drift.sh)
