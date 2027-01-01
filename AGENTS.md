# Repository Working Guidance

Single canonical working-guidance file for `bsikar/ra8-firmware`.
[`CLAUDE.md`](CLAUDE.md) and [`GEMINI.md`](GEMINI.md) point here so guidance
stays in one place.

> **Authoritative references:**
> - Style guide: [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md)
> - Ring & TrustZone world tagging: [`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md)
> - Toolchain & environments: [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md)
> - Contribution workflow & issue template: [`CONTRIBUTING.md`](CONTRIBUTING.md)
> - Hardware User's Manuals & datasheets: [`docs/reference/`](docs/reference/)

## Target Hardware

- **Primary board:** Renesas **EK-RA8D2** (`R7KA8D2KFLCAC`, 289-pin BGA) --
  Cortex-M85 @ 1 GHz (TrustZone S/NS) + Cortex-M33 @ 250 MHz, 1 MB MRAM,
  1.6 MB ECC SRAM, 64 MB Octo-SPI flash, 64 MB SDRAM, 7.0-inch 1024x600
  parallel TFT, OV5640 5 MP camera, on-board SEGGER J-Link OB.
- **Additional targets:** **FPB-RA8E1** (CM85), **FPB-RA4T1** (CM33), and
  emulated **RA8P1** (CM85 + CM33 + Ethos-U55 NPU).

## Zig Baseline

- code is **100% Zig** (0 `.c`, 0 `.h`, 0 `.h.in`, 0 `.c.in`),
  enforced by `scripts/checks/check_language_ledger.py`.
- Toolchain: **Zig 0.17.0 + LLD** (`zig build`). No vendor FSP code is copied;
  register definitions in `libs/hal/ra8_hal/src/regs/` are hand-written from the
  Renesas Hardware User's Manuals.
- External components are limited to bundled fonts (`libs/os/fw_fonts/`),
  ESP32-C6 co-processor firmware (`coprocessor/esp32c6/pins.env`), and pinned
  host tools (`pyproject.toml` / `uv.lock`, `scripts/dev/uv_release.json`).
  See [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md) and
  [`docs/third_party/`](docs/third_party/).

## Quick Reference Commands

```sh
just                                # grouped target reference
just setup                          # local Python env and git hooks
just apps::example::list            # list discovered firmware examples
just apps::build <app>              # cross-compile one example
just apps::emulator::only <app>     # boot an example on ra8-emulator (ra8_eil)
just tests::build                   # host unit tests
just tests::ci_scripts              # CI/HIL configuration self-tests
zig build shapes                    # verify app shape ledger
zig build parity                    # verify parity checks
zig build test-codecs               # verify codec checks
```

## Coding Rules

Full conventions live in [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md). Key gates:

- **Formatting:** `zig fmt --check` must pass on all `.zig` and `.zon` files.
- **Inline unit tests & file size:** Production code lives above the first
  column-0 `test` block (`test "..." {`, `test {`, or `test ident {`). Tests
  and private helpers below it are excluded from production line counts, and no
  top-level `pub ` declarations may appear below it
  (`scripts/checks/check_file_size.py`).
- **Character encoding:** Pure 7-bit ASCII only (`U+0000..U+007F`) across
  source, config, script, and documentation files.
- **No stubs / no backward-compatibility shims:** Never commit placeholder
  stubs returning fake success, and never leave deprecated aliases or wrappers;
  update all call sites in the same commit.
- **Safety discipline:** Zero dynamic heap allocation on embedded hot paths;
  validate preconditions/postconditions at module boundaries; document MC/DC
  vectors for compound boolean decisions in `libs/`; keep stack frames bounded
  ([`docs/STACK_USAGE.md`](docs/STACK_USAGE.md)).
- **HUM citations:** Register-level code must cite
  `docs/reference/ra8d2-hardware-user-manual.pdf` (R01UH1065EJ). Never cite
  in-tree files by line number ([`docs/CITATION_POLICY.md`](docs/CITATION_POLICY.md)).
- **Suppressions require evidence:** Inline lint/check suppressions must sit on
  the exact line they cover with a concise justification.
- **Terminology:** Use inclusive terminology (`co-processor`,
  `peripheral-side`, primary/secondary).

## Git, PRs, and AI Attribution Policy

- Target branch: `dev` (open PRs against `dev`; never force-push shared
  branches). Use conventional commits (`feat:`, `fix:`, `docs:`, `test:`,
  `chore:`, `refactor:`).
- **Zero AI attribution:** Never add AI co-author trailers or "Generated with"
  footers in commit messages, source comments, or docs
  ([`docs/AI_ATTRIBUTION_POLICY.md`](docs/AI_ATTRIBUTION_POLICY.md)).
- **Durable docs only:** Keep `docs/` for reference material, not scratch logs.

## Repository Layout

```text
libs/                  Domain-grouped platform libraries, SoC registers, HAL, and portable stacks
  hal/                 RA8 HAL drivers (`ra8_hal/`), MPU (`ra8_mpu/`), and chip adapters (`if_ra8_*`)
  boards/              Board profiles (`ra8_board_*`, `fw_board_rp2350`), vector tables, linker scripts
  core/                Core primitives (`fw_arch_armv8m/`, `fw_core/`, `fw_fs/`, `ra8_posix/`, `if/`)
  os/                  RTOS (`fw_rtos/`), fonts (`fw_fonts/`), graphics (`fw_gfx/`, `fw_widget/`), sync/OTA
  drivers/             Display, camera, audio, USB, storage, sensor, and power drivers
  codecs/              Compression, image, font, and layout codecs
  net/                 TCP/IP (`ra8_tcpip/`), BLE (`ra8_ble_host/`), Wi-Fi, and URL policy (`fw_net_policy/`)
  security/            TLS 1.3 (`fw_tls/`), PSA crypto (`fw_crypto/`), DFU/RoT/TrustZone NSC
apps/                  Standalone reference apps (never shared back into libs/)
examples/              Flattened per-board demos (`ek_ra8d2/`, `fpb_ra8e1/`, `fpb_ra4t1/`, `ra8p1_foundation/`, `rtos_modules/`)
tests/                 Host-side unit, integration, fuzz, EIL, and build-graph tests
tools/                 Host tooling (`ra8_dev`, `ra8_gen`, `ra8_verify`, `ra8_size_gates`, `eil_harness`, `ra8_build_checks`)
scripts/               builders/, checks/, ci/, dev/, emu/, gen/, git/, hil/, lib/, report/, secrets/
coprocessor/           ESP32-C6 co-processor build recipe and pins
docs/                  Durable reference docs, architecture, diagrams, SBOM, and vendor PDF index
```

### Adding a New Application

1. Create `examples/<board>/<newapp>/` with `src/main.zig`,
   `app.zon` (`.name`, `.board` -- defaults to `"ek_ra8d2"`, also supports `"ra8p1"`, `"fpb_ra8e1"`, `"fpb_ra4t1"`; CPU target and standalone board build path are derived automatically from `.board` -- `.stack_bytes`, `.description`, `.libs`/`.uses`),
   `verify.zon` (EIL/HIL verification manifest), and `README.md`.
2. Reuse `libs/boards/ra8_board_<board>/` for vector tables, boot code, and linker
   scripts.
3. Run `just apps::build <newapp>` -- discovery is automatic without editing
   the root `build.zig`.
4. Run `zig build shapes` and update `build/app_shape_ledger.tsv` (copy
   `zig-out/app_shape_ledger.tsv` to `build/app_shape_ledger.tsv`) whenever you
   add or modify an `app.zon` manifest so the app-shape ledger gate stays in sync.

## Key Reference Documents (`docs/reference/README.md`)

Proprietary Renesas and Espressif PDFs are gitignored and downloaded locally
from official vendor links (with SHA-256 checksums in `docs/reference/README.md`):

- `ra8d2-datasheet.pdf` (`R01DS0493EJ0130`) -- electrical specs, pin lists, summary
- `ra8d2-hardware-user-manual.pdf` (`R01UH1065EJ0130`) -- **primary** register reference
- `ra8d2-technical-brief.pdf` (`R01TB0104EJ0100`) -- high-level overview
- `ra8d2-high-temperature-operation.pdf` (`R01AN8060EJ0100`) -- application note
