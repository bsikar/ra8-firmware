# Repository Working Guidance

Read [`CLAUDE.md`](CLAUDE.md) completely before changing this repository. It is
the single repository-wide source for coding rules, validation requirements,
hardware safety, and contribution workflow.

This file is intentionally a pointer instead of a second copy. Shared guidance
belongs in `CLAUDE.md`; keeping it in one place prevents tool-specific entry
points from drifting apart.

## Pure-Zig Baseline Quick Facts

- First-party code is 100% Zig (0 `.c`, 0 `.h`, 0 `.h.in`, 0 `.c.in`), enforced by `scripts/checks/check_language_ledger.py`.
- Consolidated platform packages live under `libs/`: `libs/ra8_hal/` (HAL drivers, SoC registers in `src/regs/`, external chip defs in `src/ext/`, & shared boot in `src/boot/`), `libs/fw_arch_armv8m/` (Armv8-M primitives), and `libs/ra8_posix/` (host POSIX adapters).
- Inline unit tests in `.zig` files start at the first column-0 `test` block (`test "..." {`, `test {`, or `test ident {`): production code lives above it, all `test` blocks and private helpers below it are excluded from production line counts, and no top-level `pub ` declarations may appear below it, enforced by `scripts/checks/check_file_size.py`.

