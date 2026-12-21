# Contributing to ra8-firmware

Welcome. This is a personal exploration of the Renesas RA8 family
(EK-RA8D2, FPB-RA8E1, FPB-RA4T1, and emulated RA8P1) targeting the same
safety-integrity bar that shipping safety-critical embedded code is held to:
**IEC 61508 SIL 3** and the matching **DO-178C Level B** / **ISO 26262 ASIL C**
derivatives. The repository is FOSS under the MIT license (see `LICENSE.txt`)
and is developed entirely from the command line -- no vendor IDE artifacts, no
e2 studio.

The authoritative style guide is [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md),
and the repository-wide working rules live in `CLAUDE.md` at the repository
root. `AGENTS.md` is the compatibility entry point to those same rules. Read
the style guide and `CLAUDE.md` before contributing non-trivial code. Editor
setup is documented in [`docs/IDE.md`](docs/IDE.md).

## 1. Project goal

* Hand-written, pure-Zig bare-metal firmware targeting Renesas RA
  microcontrollers (EK-RA8D2 primary: Cortex-M85 @ 1 GHz, Cortex-M33 @ 250 MHz,
  1 MB MRAM, 1.6 MB ECC SRAM).
* Build the entire HAL and platform surface area without copying Renesas FSP
  code. FSP headers are reference material only; every line in `libs/`,
  `apps/`, and `examples/` is first-party MIT-licensed Zig under this
  project's style rules.
* Every new feature ships with host-side unit tests and (for any compound
  boolean decision) MC/DC vectors.
* Long-term the firmware tree should be qualifiable end-to-end, even though
  there are no plans to ship it into a regulated product.

## 2. Hardware target

* Board: **Renesas EK-RA8D2** (part number 968-K7EKA8D2S01001BE).
* MCU: R7KA8D2KFLCAC (RA8D2 group, 289-pin BGA).
* On-board debug probe: SEGGER J-Link OB (SWD) -- no separate probe needed; a
  single USB cable is enough to flash and debug.
* Other on-board peripherals exercised by the example apps: 7.0-inch 1024x600
  parallel TFT, OV5640 5 MP camera, 64 MB Octo-SPI flash, 64 MB SDRAM.
* Additional targets: **FPB-RA8E1** (Cortex-M85), **FPB-RA4T1** (Cortex-M33),
  and emulated **RA8P1** (Cortex-M85 + Cortex-M33 + Ethos-U55 NPU).
* The committed reference manuals live under `docs/reference/`. The
  [Hardware User's Manual](docs/reference/ra8d2-hardware-user-manual.pdf) is the
  primary citation for any register-level change.

## 3. First-time setup

```bash
git clone https://github.com/<your-fork>/ra8-firmware.git
cd ra8-firmware
/bin/bash -p scripts/dev/setup_python.sh
```

The bootstrap prerequisites are Git, `just`, **Zig 0.17.0**, a stdlib Python
3.11 through 3.14, trusted CA certificates/network access for the first fetch,
and optionally a container runtime (`podman`, `docker`, or `nerdctl`).
`setup_python.sh` creates the ignored repository-local `.venv`, installs the
exact Python lock, configures tracked hooks, and checks out submodules. It never
installs into the system Python. Windows development uses WSL2. See
`docs/PYTHON_ENVIRONMENTS.md` for lock maintenance and managed environment
ownership.

Building and cross-compiling all firmware targets and host tests uses
**Zig 0.17.0** (`zig build` + LLD), driven via the recipes in `just/` and
`scripts/`. For the full pinned container environment, open `.devcontainer/`.

## 4. Daily workflow

```text
edit -> zig fmt -> checks -> git commit
```

* Format all edited Zig files with `zig fmt`. CI enforces `zig fmt --check`.
* `just checks::local` runs the Zig host unit-test suites, and
  `just tests::ci_scripts` runs the CI/HIL configuration self-tests; full CI
  formatting and lint gates run through `ra8-ci`.
* Run checks before pushing rather than after a red pipeline.

For cross-compiled firmware iteration:

```bash
just apps::build blink                 # build one firmware example
just apps::example::list               # list every discovered firmware example
just apps::hardware::flash blink       # flash a board attached to this host
just apps::hardware::debug blink       # launch GDB on a locally attached board
```

## 5. Adding an application

The full procedure lives in `CLAUDE.md` under "Adding a new application". The
short version:

1. Create `examples/ek_ra8d2/<tier>/.../<newapp>/` -- pick the tier that
   matches the hardware-support category.
2. Add `src/main.zig`, a root `app.zon` firmware manifest, and a `README.md`.
   The board layer under `libs/ra8_board_<board>/` supplies the vector table,
   boot initialization, and linker script.
3. Add `hil.conf` only when the app participates in HIL/EIL.
4. Add unit tests (inline in `test` blocks at the bottom of `src/*.zig`, or
   in a standalone integration/fixture suite under `tests/`).
5. Run `just apps::build <newapp>` from the repository root. Discovery is
   automatic; no edit to the root `build.zig` is required.

## 6. Adding a test

* Package unit tests live inline starting at the first column-0 `test` block
  in `src/*.zig` (no top-level `pub ` declarations below it); multi-module
  integration, binary-fixture, and harness suites live under `tests/`.
* **Every compound boolean decision** added to first-party code under `libs/`
  should have a paired test that demonstrates MC/DC, documented in a `///`
  doc comment on the test.
* Do not introduce heap allocation in embedded hot paths or freestanding test
  scaffolding.

## 7. What the commit gate suite checks

The registered CI gates are the authority. They fall into these families:

* **Formatting & size** -- `zig fmt --check`, file-size limits
  (`scripts/checks/check_file_size.py`), and the pure-Zig language lock
  (`scripts/checks/check_language_ledger.py`).
* **Encoding** -- non-ASCII bytes in source and documentation files are
  rejected outright (pure 7-bit ASCII only).
* **Freestanding readiness** -- zero heap allocation on embedded hot paths;
  Cortex-M85 and Cortex-M33 cross-compile checks.
* **Citations** -- register-level changes must cite the Hardware User's
  Manual and must not cite in-tree files by line number. See
  [`docs/CITATION_POLICY.md`](docs/CITATION_POLICY.md).
* **Architecture tags** -- public modules declare their architectural ring
  and TrustZone world. See [`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md).
* **Safety** -- compound boolean decisions carry MC/DC coverage notes, and
  stack frames are bounded ([`docs/STACK_USAGE.md`](docs/STACK_USAGE.md)).
* **Provenance** -- zero AI attribution in commits or source. See
  [`docs/AI_ATTRIBUTION_POLICY.md`](docs/AI_ATTRIBUTION_POLICY.md).

## 8. PR conventions

* **Conventional commits.** Use `feat:`, `fix:`, `docs:`, `test:`, `chore:`,
  `refactor:` as appropriate.
* **No AI attribution.** Do not add `Co-Authored-By: Claude`, <!-- AI-OK: quoting the banned footer -->
  "Generated with Claude Code", or similar footers. Treat every commit <!-- AI-OK: quoting the banned footer -->
  message and comment as authored by the human contributor.
* **One logical change per commit.**
* **Run the relevant gate suite locally** before opening a PR.
* **No backward-compatibility shims.** Update every call site in the same
  commit; do not leave deprecated aliases or wrappers.

## 9. Filing an issue

Issues are the project's long-term memory. Write every issue so a reader can
reproduce the problem from scratch without guessing.

### Always include

* **Firmware identity.** Exact commit hash (`git rev-parse HEAD`) and branch,
  example app, build command, and artifact path.
* **Reproduction steps.** Every command, verbatim and in order.
* **Raw output.** Paste full console output in fenced code blocks.
* **Expected vs. actual.**
* **What is already ruled out**, and the evidence behind each ruling.

### Extra for hardware / HIL / register-level bugs

* **Bench topology.** Board, debug probe (J-Link serial number), host, and
  network wiring.
* **Register evidence.** J-Link script verbatim, absolute addresses with HUM
  chapter/section, and register semantics.
* **Bench scripts.** Exact HIL script invocations used.

### Template

```markdown
## Summary
One paragraph: what is wrong and how it manifests.

## Affected firmware
- Commit / branch: <hash> (<branch>)
- App: examples/.../<app>
- Build: <command>
- Artifact: <path to .hex/.elf>

## Bench setup
Board / debug probe / host / wiring, with every ID spelled out.

## Reproduction
Numbered, copy-pasteable commands.

## Observed data
Raw output, in full, in code blocks.

## Analysis
What the data proves; what is ruled out and why.

## Next step
```

## 10. Where to ask questions

Issues and discussions on the GitHub repository are welcome. For deeper context
on the architectural ring + TrustZone world tagging system see
[`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md); for external components
and license attribution see
[`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).
