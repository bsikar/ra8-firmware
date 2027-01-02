# Contributing to ra8-firmware

Welcome. This is a personal exploration of the Renesas RA8 family targeting
**IEC 61508 SIL 3** / **DO-178C Level B** / **ISO 26262 ASIL C** discipline:
bare-metal Zig firmware with no vendor FSP code, MIT-licensed
([`LICENSE`](LICENSE)), and developed from the command line (no vendor
IDE artifacts).

See [`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md), [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md),
and [`docs/IDE.md`](docs/IDE.md) for coding conventions and editor setup (and
[`AGENTS.md`](AGENTS.md) for the full repository-wide checklist).

## 1. First-time setup

```bash
git clone https://github.com/<your-fork>/ra8-firmware.git
cd ra8-firmware
/bin/bash -p scripts/dev/setup_python.sh setup
just hooks
```

Prerequisites: Git, `just`, **Zig 0.17.0**, and Python 3.11-3.14 (Windows
development uses WSL2).
`setup_python.sh` creates the ignored `.venv` from `pyproject.toml`/`uv.lock`
without touching system Python. See [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md)
and [`docs/PYTHON_ENVIRONMENTS.md`](docs/PYTHON_ENVIRONMENTS.md) for pinned
versions and lock maintenance.

## 2. Daily workflow

```text
edit -> zig fmt -> checks -> git commit
```

* Format edited Zig files with `zig fmt`, then run `just checks::local` and
  `just tests::ci_scripts` before pushing.
* Cross-compiled firmware iteration: `just apps::build blink`,
  `just apps::emulator::only blink`, `just apps::hardware::flash blink`,
  `just apps::hardware::debug blink`.
* **New applications & tests:** Follow "Adding a New Application" in
  [`AGENTS.md`](AGENTS.md). Place 1:1 package unit tests inline starting at the
  first column-0 `test` block in `src/*.zig` (no top-level `pub ` declarations
  below it), multi-module suites under `tests/`, and MC/DC vectors in `///` doc
  comments for compound boolean decisions in `libs/`. Keep target test
  scaffolding allocation-free.

## 3. Commit gates and PR conventions

CI enforces the coding, citation, ring/world, stack-budget, freestanding
zero-heap (`scripts/checks/check_freestanding_runtime.py`), and zero AI
attribution rules summarized in [`AGENTS.md`](AGENTS.md). Open PRs against
`dev` (the active integration branch; `main` tracks tagged releases) using one logical conventional commit per change (`feat:`, `fix:`,
`docs:`, `test:`, `chore:`, `refactor:`), and update all call sites rather than
leaving backward-compatibility shims.

## 4. Filing an issue

Write every issue so a reader can reproduce it without guessing. Include
firmware identity, verbatim commands, raw console output, expected vs. actual
behavior, and what has been ruled out (plus bench topology, debug probe serial (`ra8_probe list`),
wiring, and HUM-cited register dumps for hardware/HIL bugs):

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

## 5. Questions

GitHub issues and discussions are welcome. See [`docs/README.md`](docs/README.md)
for the documentation index and
[`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md) for external component
attribution.
