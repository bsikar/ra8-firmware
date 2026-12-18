# ra8-firmware style guide

Authoritative reference for source-code conventions in this pure-Zig repository
(0 first-party `.c`/`.h` files). Code review and CI checks expect everything
below; `CLAUDE.md` summarizes the most-violated rules, while **this file is the
style reference**.

## Table of contents

1. [Language policy and source layout](#language-policy-and-source-layout)
2. [Inline unit tests and file-size gates](#inline-unit-tests-and-file-size-gates)
3. [Formatting and doc comments](#formatting-and-doc-comments)
4. [Naming and visibility](#naming-and-visibility)
5. [Types, registers, and ABI boundaries](#types-registers-and-abi-boundaries)
6. [Program entry points](#program-entry-points)
7. [HUM citations](#hum-citations)
8. [SOLID principles in Zig](#solid-principles-in-zig)
9. [NASA Power of 10](#nasa-power-of-10)
10. [Backward compatibility (there is none)](#backward-compatibility-there-is-none)
11. [Character encoding](#character-encoding)
12. [Ring and World tagging](#ring-and-world-tagging)

## Language policy and source layout

First-party code is **100% Zig** (0 `.c` and 0 `.h` files), permanently locked
by `scripts/checks/check_language_ledger.py` against the empty allowlist in
`config/first_party_language_allowlist.txt`.

Every first-party Zig package under `libs/`, `apps/`, `examples/`, `tests/`,
and `tools/` uses the same layout:

- `src/` owns implementation modules (`src/root.zig` is the package entry point;
  private modules live in `src/internal/` or alongside `src/root.zig`).
- `tests/` owns standalone integration or multi-module test suites (1:1 unit
  tests may be inlined at the bottom of the matching `src/*.zig` file).
- Package roots hold `build.zig`, `build.zig.zon`, `app.zon`, linker scripts,
  documentation, and assets -- not stray source files.
- Consolidated platform packages live under `libs/`:
  - `libs/ra8_soc/` -- RA8 SoC register definitions (`src/*.zig`) and shared
    Cortex-M85 boot code (`boot/*.zig`).
  - `libs/arch_armv8m/` -- Armv8-M CPU architecture primitives (SCB, SysTick,
    exception handling).
  - `libs/ra8_posix/` -- host-side POSIX filesystem and stream adapters.
  - `libs/if/` and `libs/if_ra8_*` -- hardware-neutral interfaces and RA8
    chip adapters.

Do not add compatibility path fallbacks or dead flat `pub const X = mod.X;`
re-export aliases when refactoring; update every build target and caller in the
same change.

## Inline unit tests and file-size gates

Production source files are capped at **1,000 lines** by
`scripts/checks/check_file_size.py` (enforced across all tracked languages via
`scripts/checks/lint_targets.py`).

For `.zig` files, idiomatic inline unit tests are excluded from the production
line count in two ways:

1. **Strict column-0 section marker:** Place the exact line
   `// --- tests ---` at column 0 (no leading or trailing spaces, no extra
   text) at the bottom of a `src/*.zig` file. Everything from that line to EOF
   is excluded from the production line budget.
   - **Hard policy rule:** No top-level `pub ` declaration may appear below
     `// --- tests ---`. `check_file_size.py` fails the build if any top-level
     `pub ` appears in the inline test section.
   - Wire `test { _ = ...; }` in the package's `src/root.zig` so `zig build test`
     executes every inlined test block.
2. **Top-level `test` blocks:** Standalone column-0 `test "..." { ... }` and
   `test { ... }` blocks are also excluded from production line counts.

Generated files may carry a generator waiver header; hand-authored exceptions
require an explicit `FILE-SIZE-OK: <reason>` standalone comment.

## Formatting and doc comments

- **Zig:** `zig fmt` is the sole formatter (`zig fmt --check` gates CI).
- **Python:** `ruff` (`pyproject.toml`).
- **Shell:** `shfmt` + `shellcheck`.

Every `.zig` file opens with SPDX + copyright and a module doc comment (`//!`),
using `///` doc comments on public declarations:

```zig
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Graphics LCD Controller (GLCDC) driver.
//! Tag: [Ring 3 / HAL] {World: NS}
//! HUM Ch 63 "Graphics LCD Controller (GLCDC)".
```

Hash-comment code files (`.py`, `.sh`) put `# SPDX-License-Identifier: MIT` and
`# Copyright (c) 2026 Brighton Sikarskie` immediately after any shebang (and
before any `# SHEBANG-SECURITY: ...` rationale on pinned shell entrypoints).

## Naming and visibility

| Identifier kind | Convention | Example |
|---|---|---|
| Types / structs / enums | `PascalCase` | `SpiBus`, `Config` |
| Functions / methods | `camelCase` (idiomatic Zig) or `snake_case` (ABI exports) | `initOutput`, `ra8_gpio_output_init` |
| Constants / locals | `snake_case` | `default_timeout_ms` |
| Linker symbols | `g_ra8_ls_<name>` | `g_ra8_ls_stack_top` |
| Private helpers / types | Omit `pub` | `fn validateFreq(...)` |

Keep `pub` minimal: declarations used only within a file or its inline tests
below `// --- tests ---` must be non-`pub`. Do not keep dead flat
`pub const X = mod.X;` re-exports with zero external callers.

## Types, registers, and ABI boundaries

- Use exact-width Zig integer types (`u8`, `u16`, `u32`, `u64`, `i8`, `i16`,
  `i32`, `i64`) and `usize` for addresses/sizes. Never truncate register base
  addresses to `u32` on 64-bit host test builds; use `usize`.
- Use explicit-tag enums (`enum(u8)`, `enum(u32)`), `packed struct(u32)` for
  register fields, and `comptime` assertions (`if (!cond) @compileError(...)`)
  for layout invariants.
- Use `export fn ... callconv(.c)` and `extern struct` **only** where required
  by hardware/linker/ISR/TrustZone ABI boundaries or cross-unit C ABI seams
  (see [`docs/ZIG_ABI.md`](ZIG_ABI.md)). Internal Zig packages compose directly
  via `@import`.
- Access hardware registers through `libs/ra8_soc/` accessors and volatile MMIO
  helpers so host unit tests can intercept MMIO via
  `tests/mocks/src/ra8_fake_mmap.zig` and `tests/mocks/src/ra8_fake_mmio.zig`.

## Program entry points

- **Hosted tools and tests (`tools/`, `tests/`):** Standard Zig `pub fn main(...)`
  or `test "..."` blocks.
- **Freestanding firmware (`examples/`, `apps/board/`):** Bare-metal entry
  reached from `Reset_Handler` in `libs/ra8_soc/boot/vector_table.zig` (which
  invokes `SystemInit`, copies `.data`, zeroes `.bss`, and calls `main`).

## HUM citations

Every hardware register read or write carries a comment immediately above citing
the RA8D2/RA8P1 Hardware User's Manual:

```zig
// HUM Ch 11.2.8 "MSTPCRC : Module Stop Control Register C" p 446
```

Accepted formats:

```
// HUM Ch X.Y "Section name" p NNNN
// HUM Ch X.Y "Section name", p NNNN
// HUM Ch X.Y "Section name" p NNNN-MMMM
```

Chapters and page ranges should match `docs/reference/CHAPTER_MAP.md`.

## SOLID principles in Zig

- **Single Responsibility (S):** One package/module owns one concern; config
  types are separated from runtime handle state.
- **Open/Closed (O):** Drivers configure via explicit config structs and
  runtime setters rather than hardcoded constants.
- **Liskov Substitution (L):** Implementations behind `libs/if/` seams (and
  host mocks in `tests/mocks/`) are interchangeable and use consistent error
  semantics.
- **Interface Segregation (I):** Keep narrow ops interfaces (separate read,
  write, configure) instead of monolithic dispatchers.
- **Dependency Inversion (D):** Portable `libs/fw_*` modules depend on
  abstractions in `libs/if/` rather than concrete `libs/ra8_hal/` peripherals.

## NASA Power of 10

Safety-critical embedded conventions adapted for freestanding Zig:

| # | Rule | This project |
|---:|---|---|
| 1 | Simple control flow (no `goto`, `setjmp`, recursion). | Enforced in code review; Zig has no `goto`/`setjmp`. |
| 2 | Fixed upper bounds on loops. | Compliant; top-level firmware loops refresh watchdog and are exempt by convention. |
| 3 | No dynamic memory after init. | Compliant. Zero target heap; `scripts/checks/check_freestanding_runtime.py` verifies ELFs/maps have no `.heap` or libc allocators. |
| 4 | Keep functions concise (~60 lines target). | Enforced in review; split linear init paths into helpers where practical. |
| 5 | Assert preconditions and postconditions. | Compliant; validate arguments/bounds explicitly and use `comptime` checks. |
| 6 | Smallest scope and visibility. | Compliant; omit `pub` unless required externally, keep locals tight. |
| 7 | Check all return values / error unions. | Compliant; Zig requires explicit handling of every error union and non-void return. Never discard TrustZone/boot errors. |
| 8 | Limit metaprogramming complexity. | Keep `comptime` straightforward and auditable. |
| 9 | Restrict pointer indirection. | Intentional deviation for Dependency Inversion vtables in `libs/if/` and test seams. |
| 10 | Zero warnings / strict gates. | Compliant; Zig compiler errors + `zig fmt --check` + `check_file_size.py` + `check_language_ledger.py` + `check_freestanding_runtime.py`. |

## Backward compatibility (there is none)

This is a personal project with **zero backward-compatibility requirements**.

**Forbidden** (rejected in code review):

- Dead compatibility aliases (`pub const old_name = new_name;`)
- Wrapper functions kept only for "compatibility"
- Comments like `// TODO: remove old API after migration`
- Keeping unused code "just in case"

**Required**:

- Update ALL call sites in the same commit when changing APIs.
- Delete old code immediately. No staged rollouts.
- Rename types, functions, and fields freely to improve clarity.
- The `dev` integration branch must build cleanly; `main` is the release branch.

## Character encoding

All source and documentation files **must be pure 7-bit ASCII** (Unicode
0x00..0x7F). Applies to every `.zig`, `.zon`, `.md`, `.yml`, `.sh`, `.py` file
-- including comments, documentation, and string literals.

## Ring and World tagging

See [`docs/RING_AND_WORLD.md`](RING_AND_WORLD.md) for the full ring and
TrustZone world model (`[Ring N / LAYER] {World: S|NS|NSC|MIXED}`).
