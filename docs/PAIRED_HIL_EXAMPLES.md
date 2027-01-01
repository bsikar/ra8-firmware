# Paired HIL Examples & Verification Conventions

> **Note (`ADR-0024` & flattened `examples/`):** Historical C and Rust paired
> consumers (`<pair>_c`, `<pair>_rust`) and the `hw_validated/` / `hw_pending/`
> directory tiers have been retired (see
> [`docs/adr/0024-retire-non-zig-first-party-consumers.md`](adr/0024-retire-non-zig-first-party-consumers.md)).
> All examples are Zig in a flat per-board layout under
> `examples/`, and declarative verification uses per-app `verify.zon` manifests
> validated by [`tools/ra8_verify`](../tools/ra8_verify/README.md).

---

## Purpose

A paired or cross-checked example proves that one Zig library
(`libs/<domain>/<pkg>/src/`) delivers identical behavior across peer firmware
clients (or EIL vs live HIL silicon) on the EK-RA8D2 bench and in headless
emulation (`ra8-emulator`). Peer clients execute the exact same canonical
behavior vectors rather than maintaining separate test suites.

---

## Directory Layout

Every firmware example lives in a flat per-board directory:

```text
examples/ek_ra8d2/<app>/
  app.zon
  verify.zon
  README.md
  src/
    main.zig
```

1. `tools/ra8_dev` (`scripts/dev/ra8_dev.sh`) and the root Zig build graph
   (`build.zig` + `build/`) discover apps by their `app.zon` manifests.
2. `tools/ra8_verify` validates every app's `verify.zon` contract against
   `ci/hil-lanes.json` and `app.zon`, keeping EIL and HIL oracles strictly
   aligned (`EIL == HIL` `.shared` section plus optional `.eil` extensions).

---

## Building

### Root Zig Build Graph

- Single app build: `just apps::build <app>` or `zig build arm -Dapp=<app>`
  (emits ELF, HEX, BIN, and MAP under `zig-out/arm/` and checks freestanding
  runtime compliance via `scripts/checks/check_freestanding_runtime.py`).
- Cross-build every registered ARM image: `just zig::arm`.
- Run host build-graph and Zig unit suites: `just zig::test`.

---

## Flashing

### Local EK-RA8D2 Bench (`just/hw.just`)

- `ra8_probe` build and flash (default): `just apps::hardware::flash <app>`
  (invokes `scripts/dev/flash.sh` on `<app_dir>/build/<app>.hex` with
  Option-Setting/OTP safety fencing and byte-exact verification).
- OpenOCD build and flash (optional): `just apps::hardware::flash <app> ocd=1`
  (invokes `scripts/dev/openocd_flash.sh`).
- Build, flash, and stream SCI8 UART (`115200` baud):
  `just apps::hardware::monitor app=<app>`.
- Flash a prebuilt image (`.elf`, `.hex`, or `.bin`) directly from `zig-out/`:
  `scripts/dev/flash.sh <path-to-image>`.

### Automated EIL & HIL Verification

- **Manifest contract (`verify.zon`):** Every app under `examples/` declares
  its board lane(s), verification mode (such as `.uart_scrape`), positive
  `expect` verdict, negative failure markers, and timeout in `verify.zon`
  (see [`tools/ra8_verify/docs/VERIFY_ZON.md`](../tools/ra8_verify/docs/VERIFY_ZON.md)).
- **Active verification policy:** Functional examples declare an active oracle
  such as `.uart_scrape`, never bare `.alive` (reserved for intentional fault
  tests).
- **UART verdict contract:** Assert a clear, unambiguous PASS line over SCI8 at
  `115200` baud that does not collide with failure/panic literals, paired with
  negative markers so failing builds abort immediately instead of timing out.
- **Emulator parity:** Run the built ELF through `ra8-emulator`
  (`zig build eil -Dboard=ek-ra8d2` or `just apps::emulator::only <app>`) to
  verify the expected verdict line is emitted cleanly on SCI8 with zero
  negative matches or CPU faults before bench runs.
