# `verify.zon` Schema & `ra8_verify` CLI Guide

`tools/ra8_verify/` is a standalone Zig `0.17.0` tool that parses,
validates, converts, and compiles `<app>/verify.zon` contracts into a single
deterministic `manifest.json` consumed by both `ra8_eil` (emulator) and
`star-hil` (physical silicon bench).

## Monotonicity Rule (`.shared` vs `.eil`)

Every `verify.zon` separates its fields into two compile-time disjoint blocks:

- **`.shared` (`EIL == HIL`):** Lanes, verification mode (`uart_scrape`,
  `alive`, `jlink_memprobe`, `rtt_scrape`, `eth_tcp`, `c6_camera_livestream`),
  expected/negative patterns, timeouts, hardware fixtures (`sd_card`,
  `click_board`, `usb_loop`, `ethernet`, `touch_script`, `sw4_profile`), and
  optional standalone-repo `elf_rel` / `cpu1_elf_rel` paths.
- **`.eil` (emulator-only additive extensions):** `device_override`,
  `bus_errors`, `idle_skip`, execution `budgets`, strict `hardware_truth`
  counters (defaulting to exact zero MPU/SAU/bus/ECC/POEG/WDT/IWDT/MIPI faults),
  `display`, `coverage`, and CoW `fault_scenarios`.

`src/schema.zig` asserts at comptime that no field name in `EilExtensions`
shadows `SharedContract`, making it impossible for `.eil` to weaken a `.shared`
assertion.

## Minimal Example

```zig
.{
    .schema_version = 1,
    .shared = .{
        .lanes = .{"ek-ra8d2"},
        .mode = .uart_scrape,
        .expect = "blink: PASS",
        .expect_negative = .{ "HardFault", "BusFault" },
        .hil_timeout_s = 30,
    },
    .eil = .{
        .budgets = .{ .max_virtual_ms = 5000, .max_instructions = 40_000_000 },
    },
}
```

## Standalone External Repositories (e.g. `bsikar/ra8-dap-ereader`)

External repositories without `examples/`, `apps/board/`, or `ci/hil-lanes.json`
can place a single `verify.zon` at the repository root and declare explicit
`elf_rel` / `cpu1_elf_rel` paths under `.shared`. `ra8_verify` automatically
reads `.name` from root `build.zig.zon`, respects `.eil.device_override`, and
exports a ready-to-run `manifest.json` for `ra8_eil`.

## Subcommands

| Subcommand | Purpose |
| --- | --- |
| `validate <file>` | Strictly parse and validate a single `verify.zon` file |
| `check-parity` | Enforce 100% coverage and cross-check `app.zon` + `ci/hil-lanes.json` |
| `manifest export-json` | Compile all `verify.zon` contracts into `zig-out/verify/manifest.json` |
| `affected` | Compute transitive `libs/` -> `app.zon` -> `verify.zon` -> Tier-2 closure |
| `convert` / `diff-legacy` | Migrate legacy `hil.conf` + `emu_fixtures` 1:1 with zero drift |

```bash
# Validate a standalone verify.zon
ra8_verify validate verify.zon

# Export unified manifest.json
ra8_verify manifest export-json --repo-root . --out zig-out/verify/manifest.json

# Compute affected apps from changed paths
ra8_verify affected --repo-root . --changed libs/os/fw_rtos/src/mpu.zig --json
```

## Assertion-Strength Validation (`check-parity`)

For every non-excluded manifest (`exclude == null`), `ra8_verify check-parity` enforces:
- `uart_scrape` and `rtt_scrape` manifests must declare non-empty `shared.expect_negative` patterns.
- `jlink_memprobe` manifests must declare a non-empty `shared.memprobe.failure_symbol` unless explicitly opted in with `shared.memprobe.heartbeat_only = true`.
- `.mode = .alive` is disallowed in active HIL lanes (`ci/hil-lanes.json`); use `uart_scrape`, `rtt_scrape`, `jlink_memprobe`, or an explicit top-level `.exclude` with a YouTrack ticket ID.
