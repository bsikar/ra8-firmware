# Repository Working Guidance

Read [`CLAUDE.md`](CLAUDE.md) completely before changing this repository. It is
the single repository-wide source for coding rules, validation requirements,
hardware safety, and contribution workflow.

This file is intentionally a pointer instead of a second copy. Shared guidance
belongs in `CLAUDE.md`; keeping it in one place prevents tool-specific entry
points from drifting apart.

## Pure-Zig Baseline Quick Facts

- First-party code is 100% Zig (0 `.c`, 0 `.h`, 0 `.h.in`, 0 `.c.in`), enforced by `scripts/checks/check_language_ledger.py`.
- Consolidated platform packages live under `libs/`: `libs/ra8_soc/` (SoC registers & shared boot), `libs/fw_fw_arch_armv8m/` (Armv8-M primitives), and `libs/ra8_posix/` (host POSIX adapters).
- Inline unit tests in `.zig` files use the strict column-0 `// --- tests ---` marker (exact line, no leading/trailing spaces, no top-level `pub ` declarations below it), enforced by `scripts/checks/check_file_size.py`.

