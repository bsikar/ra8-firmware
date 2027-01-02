#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Both-direction selftests for the freestanding runtime ratchet.

Exercises map/nm parsing, linker-script checks, baseline ratchet evaluation
for unknown, indebted, and zero-debt apps, Zig compiler_rt allowlist policy,
source assert scanning, and RA8_FREESTANDING configuration. Imported lazily
by check_freestanding_runtime.selftest() so the detector module stays small.
"""

from __future__ import annotations

import json
import pathlib
import tempfile
from typing import Any

import check_freestanding_runtime as core
import freestanding_static_checks as static_checks


def _selftest_nm_and_map() -> list[str]:
    """Test nm parsing and map file parsing."""
    failures: list[str] = []
    mock_nm = """
0200109e T memset
0200e50c T malloc
0200e51c T free
0200e4d0 T __assert_func
02001234 T _sbrk
220801c8 B end
02003000 T __aeabi_uldivmod
"""
    syms = core.parse_nm_symbols(mock_nm)
    if "memset" not in syms or "malloc" not in syms or "__aeabi_uldivmod" not in syms:
        failures.append("nm symbol parser missed symbols")

    mock_map = """
Archive member included to satisfy reference by file (symbol)

.../libc.a(libc_a-memcmp.o)
.../libc.a(libc_a-memset.o)

Discarded input sections

 .text          0x00000000       0x60 .../libc.a(libc_a-memcmp.o)
 .text.unused   0x00000000       0x14 zig-out/arm/blink_entry.o

Memory Map

LOAD .../libc.a

.text           0x02000000     0x1000
 .text.memset   0x0200109e       0x10 .../libc.a(libc_a-memset.o)
                0x0200109e                memset
 .text.memcpy   0x02001234       0x14 zig-out/arm/app_entry.o
                0x02001234                memcpy
"""
    map_res = core.parse_map_file(mock_map)
    if "libc_a-memcmp.o" in map_res["live_archive_members"].get("libc.a", set()):
        failures.append("discarded archive member classified as live")
    if "libc_a-memset.o" not in map_res["live_archive_members"].get("libc.a", set()):
        failures.append("live archive member not detected")
    if "app_entry.o" not in map_res["symbol_providers"].get("memcpy", ""):
        failures.append(f"memcpy provider incorrect: {map_res['symbol_providers'].get('memcpy')}")

    return failures


def _selftest_linker_scripts() -> list[str]:
    """Test linker script verification."""
    failures: list[str] = []
    clean_ld = "SECTIONS { .text : { *(.text*) } > SRAM }"
    bad_ld_end = "SECTIONS { PROVIDE(end = .); }"
    bad_ld_heap = "SECTIONS { .heap : { *(._heap*) } > SRAM }"

    if static_checks.check_linker_script(clean_ld, "clean.ld"):
        failures.append("clean linker script flagged")
    if not static_checks.check_linker_script(bad_ld_end, "bad_end.ld"):
        failures.append("linker script defining 'end' not flagged")
    if not static_checks.check_linker_script(bad_ld_heap, "bad_heap.ld"):
        failures.append("linker script defining '.heap' not flagged")
    return failures


def _selftest_new_app_policy(
    mock_baseline: dict[str, Any], clean_analysis: dict[str, Any]
) -> list[str]:
    """Test strict symbol and forbidden-archive policy for unknown apps."""
    failures: list[str] = []
    if core.evaluate_against_baseline("new_app", clean_analysis, mock_baseline):
        failures.append("clean app with Zig compiler_rt helpers flagged")

    bad_sym = dict(clean_analysis, live_forbidden_symbols=["malloc"])
    if not core.evaluate_against_baseline("new_app", bad_sym, mock_baseline):
        failures.append("new forbidden malloc not flagged")

    bad_sbrk = dict(clean_analysis, live_forbidden_symbols=["_sbrk"])
    if not core.evaluate_against_baseline("new_app", bad_sbrk, mock_baseline):
        failures.append("forbidden _sbrk symbol not flagged")

    bad_prim_src = dict(
        clean_analysis,
        runtime_primitive_providers={"memset": "libc.a(libc_a-memset.o)"},
    )
    if not core.evaluate_against_baseline("new_app", bad_prim_src, mock_baseline):
        failures.append("forbidden runtime primitive provider not flagged")

    bad_libc = dict(clean_analysis, live_archive_members={"libc.a": ["libc_a-memset.o"]})
    if not core.evaluate_against_baseline("new_app", bad_libc, mock_baseline):
        failures.append("live libc member not flagged")

    bad_posix_sym = dict(clean_analysis, posix_symbols=["ra8_io_stream_posix_bind"])
    if not core.evaluate_against_baseline("new_app", bad_posix_sym, mock_baseline):
        failures.append("forbidden host-only POSIX symbol not flagged")

    bad_posix_obj = dict(clean_analysis, posix_providers={"io": "ra8_posix_io_stream.o"})
    if not core.evaluate_against_baseline("new_app", bad_posix_obj, mock_baseline):
        failures.append("forbidden host-only POSIX provider not flagged")

    arbitrary_arch = dict(
        clean_analysis, live_archive_members={"libfoo.a": ["foo.o"]}, system_archives=["libfoo.a"]
    )
    if not core.evaluate_against_baseline("new_app", arbitrary_arch, mock_baseline):
        failures.append("arbitrary unknown live archive not flagged")

    return failures


def _selftest_live_archive_fail_closed(
    mock_baseline: dict[str, Any], clean_analysis: dict[str, Any]
) -> list[str]:
    """Unknown live archives fail closed with or without system classification."""
    failures: list[str] = []
    unknown_live = dict(clean_analysis, live_archive_members={"libevil.a": ["evil.o"]})
    if not core.evaluate_against_baseline("new_app", unknown_live, mock_baseline):
        failures.append("unknown live archive without system tag not flagged")

    unknown_sys = dict(unknown_live, system_archives=["libevil.a"])
    if not core.evaluate_against_baseline("new_app", unknown_sys, mock_baseline):
        failures.append("unknown live archive with system tag not flagged")

    rt_m33 = dict(
        clean_analysis,
        live_archive_members={"libcompiler_rt_cortex_m33.a": ["compiler_rt.o"]},
    )
    if core.evaluate_against_baseline("new_app", rt_m33, mock_baseline):
        failures.append("approved Zig compiler_rt_cortex_m33 archive unexpectedly flagged")

    unknown_dead = dict(clean_analysis, discarded_archive_members={"libevil.a": ["evil.o"]})
    if core.evaluate_against_baseline("new_app", unknown_dead, mock_baseline):
        failures.append("discarded unknown archive unexpectedly flagged")

    return failures


def _selftest_zero_debt(clean_analysis: dict[str, Any]) -> list[str]:
    """Test that zero-debt baselines enforce strict invariants."""
    failures: list[str] = []
    zero_debt_baseline = {
        "apps": {
            "clean_app": {
                "forbidden_symbols": [],
                "forbidden_archives": {},
                "sbrk_provider": "none",
                "end_symbol": False,
            }
        }
    }

    if core.evaluate_against_baseline("clean_app", clean_analysis, zero_debt_baseline):
        failures.append("clean zero-debt baselined app unexpectedly flagged")

    bad_zero_prim = dict(
        clean_analysis,
        runtime_primitive_providers={"memset": "libc.a(libc_a-memset.o)"},
    )
    bad_zero_sym = dict(clean_analysis, live_forbidden_symbols=["malloc"])
    if not core.evaluate_against_baseline("clean_app", bad_zero_sym, zero_debt_baseline):
        failures.append("zero-debt baselined app with forbidden symbol not flagged")

    bad_zero_arch = dict(clean_analysis, live_archive_members={"libc.a": ["malloc.o"]})
    if not core.evaluate_against_baseline("clean_app", bad_zero_arch, zero_debt_baseline):
        failures.append("zero-debt baselined app with forbidden archive member not flagged")

    bad_zero_end = dict(clean_analysis, end_symbol_present=True)
    if not core.evaluate_against_baseline("clean_app", bad_zero_end, zero_debt_baseline):
        failures.append("zero-debt baselined app with end symbol not flagged")

    bad_zero_heap = dict(clean_analysis, has_heap_section=True)
    if not core.evaluate_against_baseline("clean_app", bad_zero_heap, zero_debt_baseline):
        failures.append("zero-debt baselined app with .heap section not flagged")

    if not core.evaluate_against_baseline("clean_app", bad_zero_prim, zero_debt_baseline):
        failures.append("zero-debt baselined app with runtime primitive from libc.a not flagged")

    bad_zero_posix = dict(clean_analysis, posix_symbols=["ra8_io_stream_posix_bind"])
    if not core.evaluate_against_baseline("clean_app", bad_zero_posix, zero_debt_baseline):
        failures.append("zero-debt baselined app with POSIX symbol not flagged")

    return failures


def _selftest_ratchet_eval() -> list[str]:
    """Test baseline evaluation."""
    mock_baseline: dict[str, Any] = {"apps": {}}
    clean_analysis = {
        "live_forbidden_symbols": [],
        "live_archive_members": {"libcompiler_rt_cortex_m85.a": ["compiler_rt.o"]},
        "system_archives": [],
        "runtime_primitive_providers": {"memset": "zig-out/arm/app_entry.o"},
        "sbrk_present": False,
        "sbrk_provider": "none",
        "end_symbol_present": False,
        "has_heap_section": False,
    }
    return (
        _selftest_new_app_policy(mock_baseline, clean_analysis)
        + _selftest_live_archive_fail_closed(mock_baseline, clean_analysis)
        + _selftest_zero_debt(clean_analysis)
    )


def _selftest_source_asserts(repo_root: pathlib.Path) -> list[str]:
    """Test source assert scanner and Zig POSIX backend invariant."""
    failures: list[str] = []
    clean_src = 'pub fn f() void { comptime { _ = 1; } }'
    bad_inc = "#include <assert.h>\nvoid f(void) {}"
    bad_call = "void f(int x) { assert(x > 0); }"

    if static_checks.check_source_asserts(clean_src, "clean.zig"):
        failures.append("clean source flagged")
    if not static_checks.check_source_asserts(bad_inc, "bad_inc.h"):
        failures.append("<assert.h> include not flagged")
    if not static_checks.check_source_asserts(bad_call, "bad_call.h"):
        failures.append("runtime assert() call not flagged")

    posix_dir = repo_root / "libs" / "core" / "ra8_posix"
    posix_zig = posix_dir / "src" / "io_stream_posix.zig"
    if not posix_zig.is_file():
        failures.append("libs/core/ra8_posix/src/io_stream_posix.zig not found")
    elif list(posix_dir.rglob("*.h")):
        failures.append("libs/core/ra8_posix still contains legacy .h headers")

    return failures


def _selftest_provider_policy(
    mock_baseline: dict[str, Any], clean_analysis: dict[str, Any]
) -> list[str]:
    """Test primitive-provider policy for unknown apps."""
    failures: list[str] = []
    prim_unknown = dict(
        clean_analysis,
        runtime_primitive_providers={"memcpy": "libfoo.a(foo.o)"},
    )
    if not core.evaluate_against_baseline("new_app", prim_unknown, mock_baseline):
        failures.append("primitive resolved to unknown archive not flagged")

    prim_pathed = dict(
        clean_analysis,
        runtime_primitive_providers={"memset": ".../libcompiler_rt_cortex_m85.a(compiler_rt.o)"},
    )
    if core.evaluate_against_baseline("new_app", prim_pathed, mock_baseline):
        failures.append("path-form allowed compiler_rt provider unexpectedly flagged")
    return failures


def _selftest_db_flags() -> list[str]:
    """Test RA8_FREESTANDING compile-database enforcement both directions."""
    failures: list[str] = []
    flagged = [{"file": "a.zig", "command": "zig build-obj -DRA8_FREESTANDING a.zig"}]
    if core.check_db_entries(flagged, must_have=True, exempt=None, label="Target"):
        failures.append("fully flagged target database unexpectedly flagged")
    if not core.check_target_db_flags(pathlib.Path("nonexistent-db.json")):
        failures.append("missing target database path not flagged")
    missing_flag = [*flagged, {"file": "b.zig", "command": "zig build-obj b.zig"}]
    if not core.check_db_entries(missing_flag, must_have=True, exempt=None, label="Target"):
        failures.append("target database entry missing the flag not flagged")

    stray_flag = [{"file": "h.zig", "command": "zig build-obj -DRA8_FREESTANDING h.zig"}]
    if not core.check_db_entries(
        stray_flag, must_have=False, exempt="-DRA8_TEST_FREESTANDING", label="Host"
    ):
        failures.append("host database entry setting the flag not flagged")

    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        db_dir = root / "examples" / "demo" / "build"
        db_dir.mkdir(parents=True)
        db_path = db_dir / "compile_commands.json"
        db_path.write_text(json.dumps(flagged), encoding="utf-8")
        if core.discover_target_dbs(root) != [db_path]:
            failures.append("per-app target database not discovered")
        if core.check_discovered_target_dbs(root):
            failures.append("flagged per-app target database unexpectedly flagged")
        db_path.write_text(json.dumps(missing_flag), encoding="utf-8")
        if not core.check_discovered_target_dbs(root):
            failures.append("unflagged per-app target database not flagged")
    return failures


def run_selftests(repo_root: pathlib.Path) -> list[str]:
    """Run every freestanding-runtime selftest; return failure strings."""
    failures = _selftest_nm_and_map() + _selftest_linker_scripts() + _selftest_ratchet_eval()
    failures.extend(_selftest_source_asserts(repo_root))
    failures.extend(_selftest_db_flags())
    mock_baseline: dict[str, Any] = {"apps": {}}
    clean_analysis: dict[str, Any] = {
        "live_forbidden_symbols": [],
        "live_archive_members": {"libcompiler_rt_cortex_m85.a": ["compiler_rt.o"]},
        "system_archives": [],
        "runtime_primitive_providers": {"memset": "zig-out/arm/app_entry.o"},
        "sbrk_present": False,
        "sbrk_provider": "none",
        "end_symbol_present": False,
        "has_heap_section": False,
    }
    failures.extend(_selftest_provider_policy(mock_baseline, clean_analysis))
    return failures

