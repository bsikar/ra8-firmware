# CLAUDE.md <!-- AI-OK: reference to CLAUDE.md -->

Single repository-wide guidance file for `ra8-firmware`. `AGENTS.md` points
here so guidance stays in one place.

> **Authoritative references:**
> - Style guide: [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md)
> - Ring & TrustZone world tagging: [`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md)
> - Hardware User's Manuals & datasheets: `docs/reference/`
> - Contribution workflow: [`CONTRIBUTING.md`](CONTRIBUTING.md)

## Target Hardware

- **Primary board:** Renesas **EK-RA8D2** (`R7KA8D2KFLCAC`, 289-pin BGA)
  - Cortex-M85 @ 1 GHz (primary, TrustZone S/NS) + Cortex-M33 @ 250 MHz (secondary)
  - 1 MB MRAM, 1.6 MB ECC SRAM, 64 MB Octo-SPI flash, 64 MB SDRAM
  - 7.0-inch 1024x600 parallel TFT, OV5640 5 MP camera, on-board SEGGER J-Link OB
- **Additional targets:** **FPB-RA8E1** (CM85), **FPB-RA4T1** (CM33), and
  emulated **RA8P1** (CM85 + CM33 + Ethos-U55 NPU).

## Pure-Zig Baseline

- First-party code is **100% Zig** (0 `.c`, 0 `.h`, 0 `.h.in`, 0 `.c.in`),
  locked to zero non-Zig files by `scripts/checks/check_language_ledger.py`.
- Toolchain: **Zig 0.17.0 + LLD** (`zig build` handles all compilation and
  linking). No vendor FSP code is copied; register definitions are written
  directly from the Renesas Hardware User's Manuals.
- External components are limited to bundled fonts (`libs/fw_fonts/`),
  ESP32-C6 co-processor firmware (`coprocessor/esp32c6/pins.env`), and pinned
  host build tools (`pyproject.toml` / `uv.lock`, `scripts/dev/uv_release.json`).
  See `THIRD_PARTY_LICENSES.md` and `docs/SOUP/`.

## Quick Reference Commands

```sh
just                                # grouped target reference
just setup                          # local Python env and git hooks
just apps::example::list            # list discovered firmware examples
just apps::build <app>              # cross-compile one example
just apps::emulator::run <app>      # boot an example on ra8-emulator
just tests::build                   # host unit tests
just tests::ci_scripts              # CI/HIL configuration self-tests
zig build shapes                    # verify app shape ledger
zig build parity                    # verify parity checks
zig build test-soup                 # verify external component checks
```

## Coding Rules

- **Formatting:** `zig fmt --check` must pass on all `.zig` and `.zon` files.
- **Inline unit tests:** Start inline unit tests in `.zig` files at the first
  column-0 `test` block (`test "..." {`, `test {`, or `test ident {`). Everything
  from that block to EOF (tests and private helpers) is excluded from production
  line counts, and no top-level `pub ` declarations may appear below it.
  Enforced by `scripts/checks/check_file_size.py`.
- **Character encoding:** Pure 7-bit ASCII only (U+0000..U+007F) across all
  source, config, script, and documentation files.
- **No stubs:** Do not commit placeholder stubs returning fake success. Block
  missing-hardware paths explicitly and document the reason.
- **No backward-compatibility shims:** Update all call sites in the same
  commit; do not leave deprecated aliases or wrappers.
- **Safety discipline:**
  - Zero dynamic heap allocation on embedded hot paths.
  - Validate preconditions and postconditions at module boundaries.
  - Document MC/DC coverage vectors for compound boolean decisions in `libs/`.
  - Keep stack frames bounded (`zig build stack-usage` / `tools/ra8_size_gates`).
- **HUM citations:** Register-level code must cite the Hardware User's Manual
  (`docs/reference/ra8d2-hardware-user-manual.pdf`, R01UH1065EJ). Never cite
  in-tree files by line number. See `docs/CITATION_POLICY.md`.
- **Suppressions require evidence:** Inline lint/check suppressions must sit
  on the exact line they cover with a concise justification.
- **Terminology:** Use inclusive terminology (`co-processor`, `peripheral-side`,
  primary/secondary).

## Git, PRs, and AI Attribution Policy

- Target branch: `dev` (open PRs against `dev`; never force-push shared branches).
- Use conventional commit prefixes (`feat:`, `fix:`, `docs:`, `test:`, `chore:`,
  `refactor:`).
- **Zero AI attribution:** Never add AI co-author trailers or "Generated with"
  footers in commit messages, source comments, or docs. See
  `docs/AI_ATTRIBUTION_POLICY.md`.
- **Repository layout:** Keep `docs/` for durable reference material, not
  scratch logs or temporary notes.

## Repository Layout

```text
libs/                  Platform libraries, SoC registers, HAL, and portable stacks
  ra8_hal/             HAL drivers, SoC registers (src/regs/*.zig), ext chips (src/ext/*.zig), and shared boot (src/boot/*.zig)
  fw_arch_armv8m/         Armv8-M core primitives (SCB, SysTick, exception handling)
  ra8_posix/           Host-side POSIX filesystem and stream adapters
  ra8_board_*/         Board profiles, vector tables, and linker scripts
  if/, if_ra8_*        Hardware-neutral interfaces and RA8 chip adapters
  fw_*/                Portable firmware subsystems (RTOS, TLS, FS, gfx, NPU, audio)
apps/                  Standalone reference applications (never shared back into libs/)
examples/              Per-library and per-board demos (auto-discovered via app.zon)
tests/                 Host-side unit, integration, and build-graph tests
tools/                 Host tooling (ra8_emulator submodule, ra8_dev, ra8_gen, ra8_size_gates)
scripts/               builders/, checks/, ci/, dev/, emu/, gen/, git/, hil/, lib/, report/, secrets/
coprocessor/           ESP32-C6 co-processor build recipe and pins
docs/                  Durable reference docs, architecture, style guide, and PDFs
```

### Adding a new application

1. Create `examples/<board>/<tier>/.../<newapp>/` with:
   - `src/main.zig` (application entry point)
   - `app.zon` (`.name`, `.stack_bytes`, `.description`, `.libs`/`.uses`)
   - `README.md` (purpose, execution, validation status; add `hil.conf` only for HIL/EIL)
2. Reuse the board layer under `libs/ra8_board_<board>/` for vector tables,
   boot code, and linker scripts.
3. Run `just apps::build <newapp>` -- discovery is automatic without editing
   the root `build.zig`.

## Key Reference Documents

Under `docs/reference/`:

- `ra8d2-datasheet.pdf` (R01DS0493EJ) -- electrical specs, pin lists, feature summary
- `ra8d2-hardware-user-manual.pdf` (R01UH1065EJ) -- **primary** register reference
- `ra8d2-technical-brief.pdf` (R01TB0104EJ) -- high-level overview
- `ra8d2-high-temperature-operation.pdf` (R01AN8060EJ) -- application note
