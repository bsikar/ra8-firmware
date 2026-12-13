# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie

set working-directory := ".."

# Show check help menu
default:
    @echo "PRE-COMMIT VERIFICATION"
    @echo ""
    @echo "COMMANDS:"
    @echo "  just checks::local                  Run pre-commit checks natively (macOS/Linux)"
    @echo "  just checks::language-ledger        Verify shrinking non-Zig language allowlist"

# Local pre-commit verification natively (macOS/Linux)
local:
    "{{ just_executable() }}" zig::test
    bash tests/run_tests.sh

# RA8FW-618 slice 2: enforce the portable rows in libs/README.md
portability:
    python3 tools/check_portability.py --self-test
    python3 tools/check_portability.py

# RA8FW-1068: the throwaway-object gate cannot see what only a real image
# build catches (ARM-only asm). Slow; run it when the portable rows change.
[private]
portability-image-builds:
    python3 tools/check_portability.py --image-builds

# RA8FW-998: the committed font atlases decode byte-for-byte to the v1
# quantized coverage (v2 saves 29.4% over v1). Runs the atlas verifier so the
# format has a standing consumer instead of a one-shot check.
atlas-parity:
    python3 scripts/gen/test_atlas_v2.py

# RA8FW-1001: every kept generator must regenerate its committed output
# byte-identically. The gate re-runs each registered generator in a
# throwaway worktree under the locked Python environment (RA8_TOOL_VENV or
# .venv; it refuses a bare interpreter, whose Pillow bundles a different
# FreeType build) and fails on any tracked-path drift. Currently reporting:
# the 2026-10-28 first run found 8 drifting generators; the findings are
# queued as follow-up slices.
regen-drift:
    bash scripts/checks/check_regen_drift.sh

# RA8FW-1456: per-app ELF structural parity check (Zig vs CMake)
elf-parity cmake_dir zig_dir="zig-out/arm":
    python3 scripts/checks/check_elf_parity.py --cmake-dir "{{ cmake_dir }}" --zig-dir "{{ zig_dir }}"

# RA8FW-1456: self-test the ELF structural parity checker
elf-parity-selftest:
    python3 scripts/checks/check_elf_parity.py --selftest

# RA8FW-1503: reject new CMake files and non-shrinking CMake edits outside deletions
cmake-freeze base="origin/dev" head="HEAD":
    python3 scripts/checks/check_cmake_freeze.py --base "{{ base }}" --head "{{ head }}"

# RA8FW-1561: enforce the shrinking first-party non-Zig language allowlist
language-ledger:
    python3 scripts/checks/check_language_ledger.py --selftest
    python3 scripts/checks/check_language_ledger.py
