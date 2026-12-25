# `ra8_verify` — Unified Declarative Verification Tooling (RFC 0002 Rev 2 §2)

Standalone pure-Zig `0.17.0` package (`.dependencies = .{}`) implementing:

- **`<app>/verify.zon` strongly-typed schema** (`src/schema.zig`): strictly separates `.shared` (`EIL == HIL` contract) from additive `.eil` extensions (budgets, hardware-truth counters, display golden assertions, coverage floors, CoW `fault_scenarios`), with compile-time monotonicity enforcement.
- **Native Zig `app.zon` & `ci/hil-lanes.json` parsing** (`src/app_zon.zig`, `src/hil_lanes.zig`): zero custom Python/shell ZON parsers.
- **Legacy `hil.conf` + `emu_fixtures` converter** (`ra8_verify convert`): converts `<app>/hil.conf`, `HIL_EMU_ARGS`, `scripts/emu/emu_fixtures.sh`, `tools/ra8_emu_hil/src/emu_fixtures.zig`, and `scripts/emu/smoke_apps.sh` into typed `<app>/verify.zon` files.
- **Parity gate** (`ra8_verify check-parity`): enforces 100% coverage across `ci/hil-lanes.json` `app_roots` + `examples/ra8p1_foundation`, cross-validates against sibling `app.zon` (`board`, `stack_bytes`, `trust_zone`, `ns`, `cpu1`, `txm_manager`), and validates fixture/SW4/golden fidelity.
- **Compiled JSON manifest export** (`ra8_verify manifest export-json`): emits `zig-out/verify/manifest.json` so `star-hil` physical bench runners and `ra8_eil` consume pure JSON directly.
- **Legacy 1:1 diff verifier** (`ra8_verify diff-legacy`): verifies generated or committed `<app>/verify.zon` files match legacy `hil.conf` + `emu_fixtures` across all 4 target classes (`ek-ra8d2`, `fpb-ra8e1`, `fpb-ra4t1`, `ra8p1`).
- **Transitive affected closure** (`ra8_verify affected --changed <files>`): computes exact `libs/` / `apps/shared_libs/` -> `app.zon` -> `verify.zon` -> per-board & Tier-2 suite closure while keeping ARM ELF build caches orthogonal to `verify.zon` edits.

## Usage

```bash
cd tools/ra8_verify
zig build test
zig build run -- convert --dry-run
zig build run -- convert --out-dir /tmp/verify-staged
zig build run -- check-parity --verify-overlay /tmp/verify-staged
zig build run -- diff-legacy --verify-overlay /tmp/verify-staged
zig build run -- manifest export-json --verify-overlay /tmp/verify-staged --out /tmp/manifest.json
zig build run -- affected --verify-overlay /tmp/verify-staged --changed examples/ek_ra8d2/hw_validated/hil/import_reader/verify.zon --json
```
