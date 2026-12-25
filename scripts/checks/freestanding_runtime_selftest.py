#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Both-direction selftests for the freestanding runtime ratchet.

Exercises map/nm parsing, linker-script checks, baseline ratchet evaluation
for unknown, indebted, and zero-debt apps, archive allowlist policy, source
assert scanning, and RA8_FREESTANDING configuration. Imported lazily by
check_freestanding_runtime.selftest() so the detector module stays small.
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

.../libg_nano.a(libc_a-memcmp.o)
.../libg_nano.a(libc_a-memset.o)
.../libnosys.a(close.o)

Discarded input sections

 .text          0x00000000       0x60 .../libg_nano.a(libc_a-memcmp.o)
 .text._sbrk    0x00000000       0x14 CMakeFiles/blink.elf.dir/.../ra8_sbrk_trap.c.obj

Memory Map

LOAD .../libnosys.a

.text           0x02000000     0x1000
 .text.memset   0x0200109e       0x10 .../libg_nano.a(libc_a-memset.o)
                0x0200109e                memset
 .text._sbrk    0x02001234       0x14 CMakeFiles/app.elf.dir/.../ra8_sbrk_trap.c.obj
                0x02001234                _sbrk
"""
    map_res = core.parse_map_file(mock_map)
    if "libc_a-memcmp.o" in map_res["live_archive_members"].get("libg_nano.a", set()):
        failures.append("discarded archive member classified as live")
    if "libc_a-memset.o" not in map_res["live_archive_members"].get("libg_nano.a", set()):
        failures.append("live archive member not detected")
    if "close.o" in map_res["live_archive_members"].get("libnosys.a", set()):
        failures.append("LOAD-only archive member classified as live")
    if "ra8_sbrk_trap" not in map_res["symbol_providers"].get("_sbrk", ""):
        failures.append(f"_sbrk provider incorrect: {map_res['symbol_providers'].get('_sbrk')}")

    mock_bad_map = """
Memory Map
.text           0x02000000     0x1000
 .text._sbrk    0x02001234       0x20 .../libnosys.a(sbrk.o)
                0x02001234                _sbrk
"""
    bad_map_res = core.parse_map_file(mock_bad_map)
    if "sbrk.o" not in bad_map_res["symbol_providers"].get("_sbrk", ""):
        failures.append("libnosys sbrk provider was not flagged")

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
        failures.append("clean app with libgcc helpers flagged")

    bad_sym = dict(clean_analysis, live_forbidden_symbols=["malloc"])
    if not core.evaluate_against_baseline("new_app", bad_sym, mock_baseline):
        failures.append("new forbidden malloc not flagged")

    bad_prim_src = dict(
        clean_analysis,
        runtime_primitive_providers={"memset": "libg_nano.a(libc_a-memset.o)"},
    )
    if not core.evaluate_against_baseline("new_app", bad_prim_src, mock_baseline):
        failures.append("forbidden runtime primitive provider not flagged")

    bad_nosys = dict(clean_analysis, live_archive_members={"libnosys.a": ["close.o"]})
    if not core.evaluate_against_baseline("new_app", bad_nosys, mock_baseline):
        failures.append("live libnosys member not flagged")

    bad_nano = dict(clean_analysis, live_archive_members={"libg_nano.a": ["libc_a-memset.o"]})
    if not core.evaluate_against_baseline("new_app", bad_nano, mock_baseline):
        failures.append("live newlib-nano member not flagged")

    bad_posix_sym = dict(clean_analysis, posix_symbols=["ra8_io_stream_posix_bind"])
    if not core.evaluate_against_baseline("new_app", bad_posix_sym, mock_baseline):
        failures.append("forbidden host-only POSIX symbol not flagged")

    bad_posix_obj = dict(clean_analysis, posix_providers={"io": "ra8_io_stream_posix.c.obj"})
    if not core.evaluate_against_baseline("new_app", bad_posix_obj, mock_baseline):
        failures.append("forbidden host-only POSIX provider not flagged")
    failures.extend(_selftest_new_app_archives(mock_baseline, clean_analysis))
    return failures


def _selftest_new_app_archives(
    mock_baseline: dict[str, Any], clean_analysis: dict[str, Any]
) -> list[str]:
    """Test allowlist policy for compiler and unknown archives."""
    failures: list[str] = []
    libm_ok = dict(
        clean_analysis,
        live_archive_members={"libgcc.a": ["_aeabi_uldivmod.o"], "libm.a": ["libm_a-wf_acos.o"]},
        system_archives=["libgcc.a", "libm.a"],
    )
    if core.evaluate_against_baseline("new_app", libm_ok, mock_baseline):
        failures.append("approved libm member unexpectedly flagged")

    libm_unapproved = dict(
        clean_analysis,
        live_archive_members={"libm.a": ["libm_a-unapproved.o"]},
        system_archives=["libm.a"],
    )
    if not core.evaluate_against_baseline("new_app", libm_unapproved, mock_baseline):
        failures.append("unapproved live libm member not flagged")

    arbitrary_arch = dict(
        clean_analysis, live_archive_members={"libfoo.a": ["foo.o"]}, system_archives=["libfoo.a"]
    )
    if not core.evaluate_against_baseline("new_app", arbitrary_arch, mock_baseline):
        failures.append("arbitrary unknown live archive not flagged")

    libm_discarded = dict(
        clean_analysis, discarded_archive_members={"libm.a": ["libm_a-unapproved.o"]}
    )
    if core.evaluate_against_baseline("new_app", libm_discarded, mock_baseline):
        failures.append("discarded libm member unexpectedly flagged")

    libm_forbidden_sym = dict(libm_ok, live_forbidden_symbols=["malloc"])
    if not core.evaluate_against_baseline("new_app", libm_forbidden_sym, mock_baseline):
        failures.append("approved libm member that introduces forbidden symbol not flagged")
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

    project_live = dict(clean_analysis, live_archive_members={"libfw_rtos.a": ["tx_x.o"]})
    if core.evaluate_against_baseline("new_app", project_live, mock_baseline):
        failures.append("approved project archive unexpectedly flagged")

    migrated_live = dict(
        clean_analysis,
        live_archive_members={"libfw_power_profile.a": ["fw_power_profile.a.o"]},
        project_zig_archives=["libfw_power_profile.a"],
    )
    if core.evaluate_against_baseline("new_app", migrated_live, mock_baseline):
        failures.append("approved migrated Zig archive unexpectedly flagged")

    migrated_malloc = dict(migrated_live, live_forbidden_symbols=["malloc"])
    if not core.evaluate_against_baseline("new_app", migrated_malloc, mock_baseline):
        failures.append("migrated Zig archive bypassed forbidden malloc check")

    migrated_libc = dict(
        migrated_live,
        runtime_primitive_providers={"memcpy": "libc.a(libc_a-memcpy.o)"},
    )
    if not core.evaluate_against_baseline("new_app", migrated_libc, mock_baseline):
        failures.append("migrated Zig archive bypassed libc primitive check")

    project_prim = dict(
        clean_analysis,
        runtime_primitive_providers={"memset": "libra8_shared_ek_ra8d2.a(m.o)"},
    )
    if core.evaluate_against_baseline("new_app", project_prim, mock_baseline):
        failures.append("primitive from approved project archive unexpectedly flagged")

    unknown_dead = dict(clean_analysis, discarded_archive_members={"libevil.a": ["evil.o"]})
    if core.evaluate_against_baseline("new_app", unknown_dead, mock_baseline):
        failures.append("discarded unknown archive unexpectedly flagged")

    heavy_unknown = dict(
        clean_analysis,
        live_archive_members={"libevil.a": ["evil.o"]},
        sbrk_present=True,
        sbrk_provider="ra8_sbrk_trap.c.obj",
    )
    if not core.evaluate_against_baseline("heavy_app", heavy_unknown, mock_baseline):
        failures.append("debt-baselined app with unknown live archive not flagged")
    return failures


def _selftest_migrated_zig_archive_provenance() -> list[str]:
    """Require a live Zig archive to match the app output and a library recipe."""
    failures: list[str] = []
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        library = root / "libs" / "fw_power_profile"
        library.mkdir(parents=True)
        recipe = library / "build.zig"
        recipe.write_text("// first-party recipe\n", encoding="ascii")
        build = root / "examples" / "demo" / "build"
        archive = (
            build / "zig" / "fw_power_profile" / "cortex_m85" / "lib" / "libfw_power_profile.a"
        )
        archive.parent.mkdir(parents=True)
        archive.write_bytes(b"archive")
        member = "zig/fw_power_profile/cortex_m85/lib/libfw_power_profile.a(fw_power_profile.a.o)"
        map_content = f"Memory Map\n .text.zig 0x02000000 0x10 {member}\n"
        expected = {"libfw_power_profile.a"}
        parsed = core.parse_map_file(map_content, map_dir=build, repo_root=root)
        if parsed["project_zig_archives"] != expected:
            failures.append("live first-party Zig archive provenance not recognized")

        outside = root / "outside" / "libfw_power_profile.a"
        outside.parent.mkdir(parents=True)
        outside.write_bytes(b"archive")
        mixed = map_content + f" .text.other 0x02000010 0x10 {outside}(other.o)\n"
        if core.parse_map_file(mixed, map_dir=build, repo_root=root)["project_zig_archives"]:
            failures.append("external same-name archive gained project approval")

        # A dual-core app links a SECOND archive of the same library, built for
        # the other core. The per-cpu path segment is what keeps the two
        # apart, so recognition must not be pinned to the app's own core.
        per_core = build / "zig" / "fw_power_profile" / "cortex_m33" / "lib"
        per_core.mkdir(parents=True)
        (per_core / "libfw_power_profile.a").write_bytes(b"archive")
        m33_member = (
            "zig/fw_power_profile/cortex_m33/lib/libfw_power_profile.a(fw_power_profile.a.o)"
        )
        m33_map = f"Memory Map\n .text.zig 0x02000000 0x10 {m33_member}\n"
        if core.parse_map_file(m33_map, map_dir=build, repo_root=root)["project_zig_archives"] != (
            expected
        ):
            failures.append("per-core Zig archive provenance not recognized")

        # Hard-float FPU feature suffixes (+fp_armv8d16sp / +fp_armv8d16) live
        # in the CPU directory segment and must stay recognized as migrated.
        for fpu_cpu in ("cortex_m85+fp_armv8d16sp", "cortex_m33+fp_armv8d16sp"):
            fpu_dir = build / "zig" / "fw_power_profile" / fpu_cpu / "lib"
            fpu_dir.mkdir(parents=True)
            (fpu_dir / "libfw_power_profile.a").write_bytes(b"archive")
            fpu_member = (
                f"zig/fw_power_profile/{fpu_cpu}/lib/libfw_power_profile.a(fw_power_profile.a.o)"
            )
            fpu_map = f"Memory Map\n .text.zig 0x02000000 0x10 {fpu_member}\n"
            if (
                core.parse_map_file(fpu_map, map_dir=build, repo_root=root)["project_zig_archives"]
                != expected
            ):
                failures.append(f"FPU-suffixed Zig archive provenance not recognized ({fpu_cpu})")

        failures.extend(_selftest_wrapped_zig_map_sections(build, root, outside, expected))
        failures.extend(_selftest_shared_libs_zig_archive_provenance(build, root))

        recipe.unlink()
        if core.parse_map_file(map_content, map_dir=build, repo_root=root)["project_zig_archives"]:
            failures.append("Zig archive without a first-party recipe gained approval")
    return failures


def _selftest_multi_archive_zig_provenance(
    build: pathlib.Path,
    root: pathlib.Path,
) -> list[str]:
    """Verify multi-archive and table-driven Zig packages fail closed on forged names."""
    failures: list[str] = []
    # Multi-archive packages whose Zig output prefix holds sibling library names
    # (e.g. zig/fw_epub/<cpu>/lib/libfw_epub_open.a) must pass when the recipe
    # declares both archives, while undeclared archive names under the same
    # prefix still fail closed.
    epub_dir = root / "apps" / "shared_libs" / "epub"
    epub_dir.mkdir(parents=True)
    (epub_dir / "build.zig").write_text(
        'const a = b.addLibrary(.{\n    .name = "fw_epub",\n});\n'
        'const o = b.addLibrary(.{\n    .name = "fw_epub_open",\n});\n',
        encoding="ascii",
    )
    epub_out = build / "zig" / "fw_epub" / "cortex_m33" / "lib"
    epub_out.mkdir(parents=True)
    (epub_out / "libfw_epub_open.a").write_bytes(b"archive")
    (epub_out / "libforged.a").write_bytes(b"archive")
    epub_member = "zig/fw_epub/cortex_m33/lib/libfw_epub_open.a(fw_epub_open_zcu.o)"
    if core.parse_map_file(
        f"Memory Map\n .text.zig 0x02000000 0x10 {epub_member}\n",
        map_dir=build,
        repo_root=root,
    )["project_zig_archives"] != {"libfw_epub_open.a"}:
        failures.append("split-archive package member under zig/<pkg>/... not recognized")
    # Table-driven multi-archive specs (e.g. compat_specs -> .name = spec.name)
    deflate_dir = root / "apps" / "shared_libs" / "fw_deflate"
    deflate_dir.mkdir(parents=True)
    (deflate_dir / "build.zig").write_text(
        'const specs = [_]struct{ name: []const u8 }{ .{ .name = "fw_deflate_archive_api" } };\n'
        "for (specs) |spec| {\n"
        "    _ = b.addLibrary(.{ .name = spec.name, .linkage = .static, .root_module = m });\n"
        "}\n",
        encoding="ascii",
    )
    (epub_out / "libfw_deflate_archive_api.a").write_bytes(b"archive")
    deflate_member = "zig/fw_epub/cortex_m33/lib/libfw_deflate_archive_api.a(miniz_zcu.o)"
    if core.parse_map_file(
        f"Memory Map\n .text.zig 0x02000000 0x10 {deflate_member}\n",
        map_dir=build,
        repo_root=root,
    )["project_zig_archives"] != {"libfw_deflate_archive_api.a"}:
        failures.append("table-driven Zig spec archive name not recognized")
    forged_member = "zig/fw_epub/cortex_m33/lib/libforged.a(forged_zcu.o)"
    if core.parse_map_file(
        f"Memory Map\n .text.zig 0x02000000 0x10 {forged_member}\n",
        map_dir=build,
        repo_root=root,
    )["project_zig_archives"]:
        failures.append("undeclared archive under valid zig/<pkg>/ prefix gained approval")

    return failures


def _selftest_shared_libs_zig_archive_provenance(
    build: pathlib.Path,
    root: pathlib.Path,
) -> list[str]:
    """Verify apps/shared_libs Zig archives require a first-party build.zig recipe."""
    failures: list[str] = []
    shared_lib = root / "apps" / "shared_libs" / "longstrip"
    shared_lib.mkdir(parents=True)
    shared_recipe = shared_lib / "build.zig"
    shared_recipe.write_text(
        'const lib = b.addLibrary(.{\n    .name = "fw_longstrip",\n});\n',
        encoding="ascii",
    )
    shared_arch = build / "zig" / "longstrip" / "cortex_m85+fp_armv8d16sp" / "lib"
    shared_arch.mkdir(parents=True)
    (shared_arch / "libfw_longstrip.a").write_bytes(b"archive")
    shared_member = "zig/longstrip/cortex_m85+fp_armv8d16sp/lib/libfw_longstrip.a(longstrip_zcu.o)"
    shared_map = f"Memory Map\n .text.zig 0x02000000 0x10 {shared_member}\n"
    parsed = core.parse_map_file(shared_map, map_dir=build, repo_root=root)
    if parsed["project_zig_archives"] != {"libfw_longstrip.a"}:
        failures.append("apps/shared_libs Zig archive provenance not recognized")
    shared_recipe.unlink()
    if core.parse_map_file(shared_map, map_dir=build, repo_root=root)["project_zig_archives"]:
        failures.append("apps/shared_libs Zig archive without recipe gained approval")
    # First-party packages in arch/ or multi-archive build.zig recipes (where
    # `.name = "<archive>"` differs from the package directory) must be admitted
    # while undeclared sibling names under zig/ continue to fail closed.
    arch_dir = root / "arch" / "armv8m"
    arch_dir.mkdir(parents=True)
    arch_recipe = arch_dir / "build.zig"
    arch_recipe.write_text(
        'const lib = b.addLibrary(.{\n    .name = "fw_arch_armv8m",\n});\n',
        encoding="ascii",
    )
    arch_lib = build / "zig" / "fw_arch_armv8m" / "cortex_m85+fp_armv8d16sp" / "lib"
    arch_lib.mkdir(parents=True)
    (arch_lib / "libfw_arch_armv8m.a").write_bytes(b"archive")
    arch_member = (
        "zig/fw_arch_armv8m/cortex_m85+fp_armv8d16sp/lib/libfw_arch_armv8m.a(fw_arch_armv8m_zcu.o)"
    )
    arch_map = f"Memory Map\n .text.zig 0x02000000 0x10 {arch_member}\n"
    if core.parse_map_file(arch_map, map_dir=build, repo_root=root)["project_zig_archives"] != {
        "libfw_arch_armv8m.a"
    }:
        failures.append("arch/ multi-archive Zig package provenance not recognized")

    bogus_lib = build / "zig" / "unlisted_pkg" / "cortex_m85+fp_armv8d16sp" / "lib"
    bogus_lib.mkdir(parents=True)
    (bogus_lib / "libunlisted_pkg.a").write_bytes(b"archive")
    bogus_member = "zig/unlisted_pkg/cortex_m85+fp_armv8d16sp/lib/libunlisted_pkg.a(unlisted_zcu.o)"
    bogus_map = f"Memory Map\n .text.zig 0x02000000 0x10 {bogus_member}\n"
    if core.parse_map_file(bogus_map, map_dir=build, repo_root=root)["project_zig_archives"]:
        failures.append("undeclared archive name under zig/ gained project approval")

    failures.extend(_selftest_multi_archive_zig_provenance(build, root))

    arch_recipe.unlink()
    if core.parse_map_file(arch_map, map_dir=build, repo_root=root)["project_zig_archives"]:
        failures.append("arch/ Zig archive without recipe gained approval")
    return failures


def _selftest_wrapped_zig_map_sections(
    build: pathlib.Path,
    root: pathlib.Path,
    outside: pathlib.Path,
    expected: set[str],
) -> list[str]:
    """Verify wrapped two-line GNU ld sections participate in provenance checks."""
    failures: list[str] = []
    # GNU ld wraps section names >= 14 chars onto their own line ahead of
    # addr/size/archive(member); wrapped Zig runtime-primitive sections must
    # still populate both live_archive_members and project_zig_archives.
    wrapped_map = (
        "Memory Map\n"
        " .text..Lfreestanding_abi.memset\n"
        "                0x321021dc       0x10 "
        "zig/fw_power_profile/cortex_m85+fp_armv8d16sp/lib/"
        "libfw_power_profile.a(fw_power_profile_zcu.o)\n"
        "                0x321021dc                memset\n"
    )
    wrapped_parsed = core.parse_map_file(wrapped_map, map_dir=build, repo_root=root)
    if wrapped_parsed["project_zig_archives"] != expected:
        failures.append("wrapped two-line Zig archive section missed for provenance")
    if "fw_power_profile_zcu.o" not in wrapped_parsed["live_archive_members"].get(
        "libfw_power_profile.a", set()
    ):
        failures.append("wrapped two-line archive member missed in live_archive_members")

    # Negative direction: wrapped section for an outside archive gets no approval.
    wrapped_outside = (
        wrapped_map
        + " .text..Lfreestanding_abi.memmove\n"
        + f"                0x321021fc       0x20 {outside}(other.o)\n"
    )
    outside_parsed = core.parse_map_file(wrapped_outside, map_dir=build, repo_root=root)
    if outside_parsed["project_zig_archives"]:
        failures.append("wrapped outside archive incorrectly gained project approval")
    return failures


def _selftest_debt_ratchet(mock_baseline: dict[str, Any]) -> list[str]:
    """Test that recorded debt ratchets without authorizing new archives."""
    failures: list[str] = []
    heavy_ok = {
        "live_forbidden_symbols": ["malloc", "free"],
        "live_archive_members": {"libnosys.a": ["close.o"]},
        "sbrk_present": True,
        "sbrk_provider": "ra8_sbrk_trap.c.obj",
        "end_symbol_present": False,
        "has_heap_section": False,
    }
    if core.evaluate_against_baseline("heavy_app", heavy_ok, mock_baseline):
        failures.append("heavy app within baseline flagged")

    heavy_realloc = dict(heavy_ok, live_forbidden_symbols=["malloc", "free", "realloc"])
    if not core.evaluate_against_baseline("heavy_app", heavy_realloc, mock_baseline):
        failures.append("debt expansion not flagged")

    # Recorded debt never authorizes an unapproved archive: the allowlist is
    # absolute on the ratchet path too.
    heavy_libm = dict(
        heavy_ok,
        live_archive_members={"libnosys.a": ["close.o"], "libm.a": ["libm_a-unapproved.o"]},
        system_archives=["libm.a"],
    )
    if not core.evaluate_against_baseline("heavy_app", heavy_libm, mock_baseline):
        failures.append("debt-baselined app with unapproved libm member not flagged")

    heavy_unknown = dict(
        heavy_ok,
        live_archive_members={"libfoo.a": ["foo.o"]},
        system_archives=["libfoo.a"],
    )
    if not core.evaluate_against_baseline("heavy_app", heavy_unknown, mock_baseline):
        failures.append("debt-baselined app with unknown live archive not flagged")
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
        runtime_primitive_providers={"memset": "libg_nano.a(libc_a-memset.o)"},
    )
    bad_zero_sym = dict(clean_analysis, live_forbidden_symbols=["malloc"])
    if not core.evaluate_against_baseline("clean_app", bad_zero_sym, zero_debt_baseline):
        failures.append("zero-debt baselined app with forbidden symbol not flagged")

    bad_zero_arch = dict(clean_analysis, live_archive_members={"libnosys.a": ["close.o"]})
    if not core.evaluate_against_baseline("clean_app", bad_zero_arch, zero_debt_baseline):
        failures.append("zero-debt baselined app with forbidden archive member not flagged")

    bad_zero_end = dict(clean_analysis, end_symbol_present=True)
    if not core.evaluate_against_baseline("clean_app", bad_zero_end, zero_debt_baseline):
        failures.append("zero-debt baselined app with end symbol not flagged")

    bad_zero_heap = dict(clean_analysis, has_heap_section=True)
    if not core.evaluate_against_baseline("clean_app", bad_zero_heap, zero_debt_baseline):
        failures.append("zero-debt baselined app with .heap section not flagged")

    if not core.evaluate_against_baseline("clean_app", bad_zero_prim, zero_debt_baseline):
        failures.append(
            "zero-debt baselined app with runtime primitive from libg_nano.a not flagged"
        )

    bad_zero_sbrk = dict(
        clean_analysis,
        sbrk_present=True,
        sbrk_provider="ra8_sbrk_trap.c.obj",
    )
    if not core.evaluate_against_baseline("clean_app", bad_zero_sbrk, zero_debt_baseline):
        failures.append("zero-debt baselined app with newly-live _sbrk not flagged")

    bad_zero_posix = dict(clean_analysis, posix_symbols=["ra8_io_stream_posix_bind"])
    if not core.evaluate_against_baseline("clean_app", bad_zero_posix, zero_debt_baseline):
        failures.append("zero-debt baselined app with POSIX symbol not flagged")

    bad_zero_posix_obj = dict(clean_analysis, posix_providers={"io": "ra8_io_stream_posix.c.obj"})
    if not core.evaluate_against_baseline("clean_app", bad_zero_posix_obj, zero_debt_baseline):
        failures.append("zero-debt baselined app with POSIX provider not flagged")

    return failures


def _selftest_ratchet_eval() -> list[str]:
    """Test baseline ratchet evaluation."""
    mock_baseline = {
        "apps": {
            "heavy_app": {
                "forbidden_symbols": ["malloc", "free"],
                "forbidden_archives": {"libnosys.a": ["close.o"]},
                "sbrk_provider": "ra8_sbrk_trap.c.obj",
                "end_symbol": False,
            }
        }
    }

    clean_analysis = {
        "live_forbidden_symbols": [],
        "live_archive_members": {"libgcc.a": ["_aeabi_uldivmod.o"]},
        "system_archives": ["libgcc.a"],
        "runtime_primitive_providers": {"memset": "ra8_freestanding_mem.c.obj"},
        "sbrk_present": False,
        "sbrk_provider": "none",
        "end_symbol_present": False,
        "has_heap_section": False,
    }
    return (
        _selftest_new_app_policy(mock_baseline, clean_analysis)
        + _selftest_live_archive_fail_closed(mock_baseline, clean_analysis)
        + _selftest_debt_ratchet(mock_baseline)
        + _selftest_zero_debt(clean_analysis)
    )


def _selftest_scripts_and_ratchet() -> list[str]:
    """Test linker script verification and baseline ratchet evaluation."""
    return _selftest_linker_scripts() + _selftest_ratchet_eval()


def _selftest_source_asserts(repo_root: pathlib.Path) -> list[str]:
    """Test source assert scanner."""
    failures: list[str] = []
    clean_src = 'void f(void) { static_assert(1, "ok"); RA8_ASSERT(x > 0, "msg"); }'
    bad_inc = "#include <assert.h>\nvoid f(void) {}"
    bad_call = "void f(int x) { assert(x > 0); }"

    if static_checks.check_source_asserts(clean_src, "clean.c"):
        failures.append("clean source with static_assert/RA8_ASSERT flagged")
    if not static_checks.check_source_asserts(bad_inc, "bad_inc.c"):
        failures.append("<assert.h> include not flagged")
    if not static_checks.check_source_asserts(bad_call, "bad_call.c"):
        failures.append("runtime assert() call not flagged")

    # Target esp-hosted assert must fail
    esp_hosted_bad = "void f(void) { assert(bus != NULL); }"
    if not static_checks.check_source_asserts(
        esp_hosted_bad, "port/esp-hosted/src/ra8_esp_hosted_spi.c"
    ):
        failures.append("target esp-hosted assert() not flagged")

    macro_redirect = (
        '#include "ra8_check.h"\n'
        "#ifndef assert\n"
        '#define assert(expr) RA8_ASSERT(expr, "msg")\n'
        "#endif\n"
    )
    if static_checks.check_source_asserts(
        macro_redirect, "port/esp-hosted/inc/port_esp_hosted_host_os.h"
    ):
        failures.append("macro redirect #define assert(...) incorrectly flagged")

    # Pure-Zig POSIX backend check: verify the consolidated Zig module exists
    # with zero legacy C headers left in libs/core/ra8_posix/.
    posix_zig = repo_root / "libs" / "ra8_posix" / "src" / "io_stream_posix.zig"
    if not posix_zig.is_file():
        failures.append("libs/core/ra8_posix/src/io_stream_posix.zig not found")
    elif list((repo_root / "libs" / "ra8_posix").rglob("*.h")):
        failures.append("libs/core/ra8_posix still contains legacy .h headers")

    return failures


def _selftest_provider_policy(
    mock_baseline: dict[str, Any], clean_analysis: dict[str, Any]
) -> list[str]:
    """Test primitive-provider and project-archive policy for unknown apps."""
    failures: list[str] = []
    project_arch = dict(
        clean_analysis,
        live_archive_members={"libfw_rtos.a": ["tx_thread_create.c.obj"]},
        system_archives=[],
    )
    if core.evaluate_against_baseline("new_app", project_arch, mock_baseline):
        failures.append("project-built archive unexpectedly flagged")

    prim_unknown = dict(
        clean_analysis,
        runtime_primitive_providers={"memcpy": "libfoo.a(foo.o)"},
    )
    if not core.evaluate_against_baseline("new_app", prim_unknown, mock_baseline):
        failures.append("primitive resolved to unknown archive not flagged")

    prim_libm_bad = dict(
        clean_analysis,
        live_archive_members={"libm.a": ["libm_a-unapproved.o"]},
        system_archives=["libm.a"],
        runtime_primitive_providers={"strlen": "libm.a(libm_a-unapproved.o)"},
    )
    if not core.evaluate_against_baseline("new_app", prim_libm_bad, mock_baseline):
        failures.append("primitive resolved to unapproved libm member not flagged")

    prim_libm_ok = dict(
        clean_analysis,
        live_archive_members={"libm.a": ["libm_a-wf_acos.o"]},
        system_archives=["libm.a"],
        runtime_primitive_providers={"strlen": "ra8_freestanding_str.c.obj"},
    )
    if core.evaluate_against_baseline("new_app", prim_libm_ok, mock_baseline):
        failures.append("project-resolved primitive with live libm unexpectedly flagged")

    prim_pathed = dict(
        clean_analysis,
        runtime_primitive_providers={"memset": ".../libgcc.a(_arm_muldf3.o)"},
    )
    if core.evaluate_against_baseline("new_app", prim_pathed, mock_baseline):
        failures.append("path-form allowed archive provider unexpectedly flagged")
    return failures


def _selftest_db_flags() -> list[str]:
    """Test RA8_FREESTANDING compile-database enforcement both directions."""
    failures: list[str] = []
    flagged = [{"file": "a.c", "command": "cc -DRA8_FREESTANDING -c a.c"}]
    if core.check_db_entries(flagged, must_have=True, exempt=None, label="Target"):
        failures.append("fully flagged target database unexpectedly flagged")
    if not core.check_target_db_flags(pathlib.Path("nonexistent-db.json")):
        failures.append("missing target database path not flagged")
    missing_flag = [*flagged, {"file": "b.c", "command": "cc -O2 -c b.c"}]
    if not core.check_db_entries(missing_flag, must_have=True, exempt=None, label="Target"):
        failures.append("target database entry missing the flag not flagged")

    stray_flag = [{"file": "h.c", "command": "cc -DRA8_FREESTANDING -c h.c"}]
    if not core.check_db_entries(
        stray_flag, must_have=False, exempt="-DRA8_TEST_FREESTANDING", label="Host"
    ):
        failures.append("host database entry setting the flag not flagged")

    exempt_flag = [
        {"file": "t.c", "command": "cc -DRA8_FREESTANDING -DRA8_TEST_FREESTANDING -c t.c"}
    ]
    if core.check_db_entries(
        exempt_flag, must_have=False, exempt="-DRA8_TEST_FREESTANDING", label="Host"
    ):
        failures.append("exempt freestanding-test host entry unexpectedly flagged")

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
        db_path.write_text("[]", encoding="utf-8")
        if not core.check_discovered_target_dbs(root):
            failures.append("empty per-app target database not flagged")
        if not core.check_target_db_flags(root / "examples" / "demo" / "none.json"):
            failures.append("missing target database not flagged")
    return failures


def run_selftests(repo_root: pathlib.Path) -> list[str]:
    """Run every freestanding-runtime selftest; return failure strings."""
    failures = _selftest_nm_and_map() + _selftest_scripts_and_ratchet()
    failures.extend(_selftest_migrated_zig_archive_provenance())
    failures.extend(_selftest_source_asserts(repo_root))
    failures.extend(_selftest_db_flags())
    mock_baseline: dict[str, Any] = {"apps": {}}
    clean_analysis: dict[str, Any] = {
        "live_forbidden_symbols": [],
        "live_archive_members": {"libgcc.a": ["_aeabi_uldivmod.o"]},
        "system_archives": ["libgcc.a"],
        "runtime_primitive_providers": {"memset": "ra8_freestanding_mem.c.obj"},
        "sbrk_present": False,
        "sbrk_provider": "none",
        "end_symbol_present": False,
        "has_heap_section": False,
    }
    failures.extend(_selftest_provider_policy(mock_baseline, clean_analysis))
    return failures
