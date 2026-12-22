# Contributing to ra8-firmware

Welcome. This is a personal exploration of the Renesas RA8 family targeting the
same safety-integrity bar as shipping safety-critical embedded code:
**IEC 61508 SIL 3** and the matching **DO-178C Level B** / **ISO 26262 ASIL C**
derivatives. The repository is MIT-licensed ([`LICENSE.txt`](LICENSE.txt)) and
developed from the command line -- no vendor IDE artifacts, no e2 studio.

Read [`AGENTS.md`](AGENTS.md) (canonical repository-wide working rules;
`CLAUDE.md` and `GEMINI.md` redirect there) and
[`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md) before contributing non-trivial
code. Editor setup lives in [`docs/IDE.md`](docs/IDE.md); hardware targets and
repository layout are summarized in [`AGENTS.md`](AGENTS.md).

## 1. Project goal

* Hand-written, pure-Zig bare-metal firmware for Renesas RA microcontrollers
  without copying Renesas FSP code (FSP headers are reference material only).
* Every new feature ships with host-side unit tests and (for any compound
  boolean decision in `libs/`) MC/DC vectors.
* Long-term the firmware tree should remain qualifiable end-to-end, even though
  there are no plans to ship it into a regulated product.

## 2. First-time setup

```bash
git clone https://github.com/<your-fork>/ra8-firmware.git
cd ra8-firmware
/bin/bash -p scripts/dev/setup_python.sh
```

Prerequisites: Git, `just`, **Zig 0.17.0**, Python 3.11-3.14, trusted CA
certificates/network access for the first fetch, and optionally Podman, Docker,
or nerdctl for `.devcontainer/`. `setup_python.sh` creates the ignored `.venv`
from `pyproject.toml`/`uv.lock` without touching system Python. Windows
development uses WSL2. See [`docs/TOOLCHAIN.md`](docs/TOOLCHAIN.md) and
[`docs/PYTHON_ENVIRONMENTS.md`](docs/PYTHON_ENVIRONMENTS.md) for pinned tool
versions and lock maintenance.

## 3. Daily workflow

```text
edit -> zig fmt -> checks -> git commit
```

* Format all edited Zig files with `zig fmt` (CI enforces `zig fmt --check`).
* Run `just checks::local` (Zig host suites + policy checks) and
  `just tests::ci_scripts` before pushing.
* Cross-compiled firmware iteration: `just apps::build blink`,
  `just apps::example::list`, `just apps::emulator::run blink`,
  `just apps::hardware::flash blink`, `just apps::hardware::debug blink`.

## 4. Adding an application or test

* **New application:** Follow "Adding a New Application" in
  [`AGENTS.md`](AGENTS.md) (create `examples/<board>/<tier>/.../<newapp>/`
  with `src/main.zig`, `app.zon`, `README.md`, and optional `hil.conf`).
* **New tests:** Place 1:1 package unit tests inline starting at the first
  column-0 `test` block in `src/*.zig` (no top-level `pub ` declarations below
  it); place multi-module integration and fixture suites under `tests/`.
  Document MC/DC vectors in a `///` doc comment for every compound boolean
  decision added to `libs/`, and keep target/freestanding test scaffolding
  allocation-free.

## 5. Commit gate summary and PR conventions

CI gates enforce formatting and file size (`zig fmt --check`,
`scripts/checks/check_file_size.py`, `scripts/checks/check_language_ledger.py`),
7-bit ASCII encoding, freestanding zero-heap runtime rules
(`scripts/checks/check_freestanding_runtime.py`), HUM citations
([`docs/CITATION_POLICY.md`](docs/CITATION_POLICY.md)), ring/world tags
([`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md)), stack budgets
([`docs/STACK_USAGE.md`](docs/STACK_USAGE.md)), and zero AI attribution
([`docs/AI_ATTRIBUTION_POLICY.md`](docs/AI_ATTRIBUTION_POLICY.md)).

* **Conventional commits:** `feat:`, `fix:`, `docs:`, `test:`, `chore:`,
  `refactor:`; one logical change per commit.
* **No AI attribution:** Never add `Co-Authored-By: Claude`, <!-- AI-OK: quoting the banned footer -->
  "Generated with Claude Code", or similar footers. <!-- AI-OK: quoting the banned footer -->
* **No backward-compatibility shims:** Update all call sites in the same commit.

## 6. Filing an issue

Write every issue so a reader can reproduce the problem from scratch without
guessing. Always include firmware identity (commit hash + branch, app, build
command, artifact path), verbatim reproduction commands, raw console output,
expected vs. actual behavior, and what has already been ruled out. For
hardware/HIL/register bugs, also include bench topology (board, J-Link serial,
host, wiring), verbatim J-Link scripts/register addresses with HUM citations,
and exact HIL invocations.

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

## 7. Where to ask questions

GitHub issues and discussions are welcome. See [`docs/README.md`](docs/README.md)
for the full documentation index and
[`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md) for external component
attribution.
