#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""ELF symbol and GNU ld map-file parsing helpers for check_freestanding_runtime."""

from __future__ import annotations

import pathlib
import re
import subprocess
from typing import Any

import freestanding_static_checks as static_checks

_nm_min_fields = 2
_map_input_section_fields = 4
_map_wrapped_section_fields = 3
_map_symbol_fields = 2


def parse_nm_symbols(nm_output: str) -> dict[str, str]:
    """Parse nm output into {symbol_name: symbol_type}."""
    symbols: dict[str, str] = {}
    for line in nm_output.splitlines():
        parts = line.split()
        if len(parts) > _nm_min_fields:
            sym_type, sym_name = parts[1], parts[2]
            symbols[sym_name] = sym_type
        elif len(parts) == _nm_min_fields:
            sym_type, sym_name = parts[0], parts[1]
            symbols[sym_name] = sym_type
    return symbols


def _parse_map_archive_member(
    obj_path: str,
    arch_member_re: re.Pattern[str],
) -> tuple[str, str, bool] | None:
    """Extract archive name, member name, and whether it's a system archive."""
    m = arch_member_re.search(obj_path)
    if not m:
        return None
    arch_path, member = m.group(1), m.group(2)
    arch_path_fwd = arch_path.replace("\\", "/")
    arch_name = arch_path_fwd.split("/")[-1]
    # Heuristic for system toolchain archives: absolute paths containing 'arm-none-eabi' or 'gcc'
    is_system = "/" in arch_path_fwd and (
        "arm-none-eabi" in arch_path_fwd or "gcc" in arch_path_fwd
    )
    return arch_name, member, is_system


def _parse_map_discarded(
    discarded_text: str,
    arch_member_re: re.Pattern[str],
) -> dict[str, set[str]]:
    """Collect archive members that appear only under Discarded input sections."""
    discarded: dict[str, set[str]] = {}
    for line in discarded_text.splitlines():
        res = _parse_map_archive_member(line, arch_member_re)
        if res:
            arch_name, member, _ = res
            discarded.setdefault(arch_name, set()).add(member)
    return discarded


_FIRST_PARTY_ZIG_PACKAGE_ROOTS = (
    "libs/core",
    "libs/os",
    "libs/drivers",
    "libs/boards",
    "libs/hal",
    "libs/codecs",
    "libs/net",
    "libs/security",
    "examples/ek_ra8d2/common",
    "examples/rtos_modules",
    "arch",
    "soc",
    "port",
    "coprocessor",
)



def _first_party_zig_archive_declared(repo_root: pathlib.Path, library: str) -> bool:
    """Return whether a first-party package build.zig owns `library`."""
    for pkg_root in _FIRST_PARTY_ZIG_PACKAGE_ROOTS:
        if (repo_root / pkg_root / library / "build.zig").is_file():
            return True
    for pkg_root in _FIRST_PARTY_ZIG_PACKAGE_ROOTS:
        base = repo_root / pkg_root
        if not base.is_dir():
            continue
        for recipe in base.glob("*/build.zig"):
            if not recipe.is_file():
                continue
            try:
                st = recipe.stat()
            except OSError:
                continue
            if library in static_checks.declared_zig_names_for_recipe(str(recipe), st.st_mtime_ns, st.st_size):
                return True
    return False


def _migrated_zig_archive(
    obj_path: str,
    arch_member_re: re.Pattern[str],
    map_dir: pathlib.Path | None,
    repo_root: pathlib.Path | None,
) -> str | None:
    """Recognize an archive built at the app's first-party Zig output path."""
    if map_dir is None or repo_root is None:
        return None
    match = arch_member_re.search(obj_path)
    if match is None:
        return None
    raw_archive = pathlib.Path(match.group(1))
    resolved_root = repo_root.resolve()
    try:
        archive = raw_archive if raw_archive.is_absolute() else map_dir / raw_archive
        archive = archive.resolve(strict=True)
        relative = archive.relative_to(map_dir.resolve(strict=True)).as_posix()
    except (OSError, ValueError):
        relative = None
    if relative is not None:
        migrated = re.fullmatch(r"zig/([a-z0-9_]+)/([a-z0-9_+]+)/lib/lib([a-z0-9_]+)\.a", relative)
        if migrated is not None:
            pkg_dir, library = migrated.group(1), migrated.group(3)
            if not _first_party_zig_archive_declared(repo_root, library):
                return None
            if pkg_dir != library and not _first_party_zig_archive_declared(repo_root, pkg_dir):
                return None
            return f"lib{library}.a"
    try:
        root_archive = raw_archive if raw_archive.is_absolute() else resolved_root / raw_archive
        root_archive = root_archive.resolve(strict=True)
        root_rel = root_archive.relative_to(resolved_root).as_posix()
    except (OSError, ValueError):
        return None
    zig_cached = re.fullmatch(r"\.zig-cache/o/[0-9a-f]+/lib([a-z0-9_]+)\.a", root_rel)
    if zig_cached is None:
        return None
    library = zig_cached.group(1)
    if not _first_party_zig_archive_declared(repo_root, library):
        return None
    return f"lib{library}.a"


def _extract_map_input_section(lines: list[str], index: int) -> tuple[int, str] | None:
    """Extract (size, obj_path) from a single-line or wrapped GNU ld map entry."""
    parts = lines[index].split()
    size_hex: str | None = None
    obj_path: str | None = None
    if (
        len(parts) >= _map_input_section_fields
        and parts[0].startswith(".")
        and parts[1].startswith("0x")
        and parts[2].startswith("0x")
    ):
        size_hex, obj_path = parts[2], parts[3]
    elif (
        len(parts) >= _map_wrapped_section_fields
        and parts[0].startswith("0x")
        and parts[1].startswith("0x")
        and index > 0
    ):
        # GNU ld wraps input section names >= 14 chars onto the preceding line.
        prev_parts = lines[index - 1].split()
        if len(prev_parts) == 1 and prev_parts[0].startswith("."):
            size_hex, obj_path = parts[1], parts[2]
    if size_hex is None or obj_path is None:
        return None
    try:
        return int(size_hex, 16), obj_path
    except ValueError:
        return None


def _parse_map_memory_map(
    memory_map_text: str,
    arch_member_re: re.Pattern[str],
    map_dir: pathlib.Path | None,
    repo_root: pathlib.Path | None,
) -> tuple[dict[str, set[str]], dict[str, str], set[str], set[str]]:
    """Parse the memory map for live members, providers, and system archives."""
    live_members: dict[str, set[str]] = {}
    providers: dict[str, str] = {}
    system_archives: set[str] = set()
    project_archive_paths: dict[str, bool] = {}
    lines = memory_map_text.splitlines()

    for i, line in enumerate(lines):
        parts = line.split()
        section = _extract_map_input_section(lines, i)
        if section is not None:
            size, obj_path = section
            if size > 0:
                res = _parse_map_archive_member(obj_path, arch_member_re)
                if res:
                    arch_name, member, is_system = res
                    live_members.setdefault(arch_name, set()).add(member)
                    if is_system:
                        system_archives.add(arch_name)
                    migrated = _migrated_zig_archive(obj_path, arch_member_re, map_dir, repo_root)
                    project_archive_paths[arch_name] = (
                        project_archive_paths.get(arch_name, True) and migrated == arch_name
                    )

        if (
            len(parts) == _map_symbol_fields
            and parts[0].startswith("0x")
            and not parts[1].startswith("0x")
        ):
            sym = parts[1]
            if i > 0:
                prev = lines[i - 1]
                res = _parse_map_archive_member(prev, arch_member_re)
                if res:
                    providers[sym] = f"{res[0]}({res[1]})"
                elif ".o" in prev:
                    obj_m = re.search(r"([^\s()]+\.o(?:bj)?)", prev)
                    if obj_m:
                        providers[sym] = obj_m.group(1).replace("\\", "/").split("/")[-1]

    project_zig_archives = {arch for arch, valid in project_archive_paths.items() if valid}
    return live_members, providers, system_archives, project_zig_archives


def parse_map_file(
    map_content: str,
    *,
    map_dir: pathlib.Path | None = None,
    repo_root: pathlib.Path | None = None,
) -> dict[str, Any]:
    """Parse GNU ld map file to extract live archive members and symbol providers."""
    result: dict[str, Any] = {
        "live_archive_members": {},
        "discarded_archive_members": {},
        "symbol_providers": {},
        "system_archives": set(),
        "project_zig_archives": set(),
        "has_heap_section": False,
    }

    mm_pos = map_content.find("Linker script and memory map")
    if mm_pos == -1:
        mm_pos = map_content.find("Memory Map")

    memory_map_text = map_content[mm_pos:] if mm_pos != -1 else ""
    discarded_text = map_content[:mm_pos] if mm_pos != -1 else map_content

    heap_sec_re = re.compile(r"^\s*\.heap\s+0x[0-9a-fA-F]+\s+0x[1-9a-fA-F]", re.MULTILINE)
    if heap_sec_re.search(memory_map_text):
        result["has_heap_section"] = True

    arch_member_re = re.compile(r"([^\s()]+\.a)\(([^)]+\.o(?:bj)?)\)")
    result["discarded_archive_members"] = _parse_map_discarded(discarded_text, arch_member_re)

    live_members, providers, system_archives, project_zig_archives = _parse_map_memory_map(
        memory_map_text, arch_member_re, map_dir, repo_root
    )
    result["live_archive_members"] = live_members
    result["symbol_providers"] = providers
    result["system_archives"] = system_archives
    result["project_zig_archives"] = project_zig_archives
    return result


def _run_readelf_heap_check(readelf_bin: str | None, elf_path: pathlib.Path) -> bool:
    """Return True if readelf detects a .heap section."""
    if not readelf_bin:
        return False
    r_proc = subprocess.run(  # noqa: S603  # trusted tool binary
        [readelf_bin, "-S", str(elf_path)],
        capture_output=True,
        text=True,
        check=False,
    )
    if r_proc.returncode != 0:
        return False
    return any(re.search(r"\[\s*\d+\]\s+\.heap\b", line) for line in r_proc.stdout.splitlines())


def _read_symbols_and_heap(
    elf_path: pathlib.Path, nm_bin: str, readelf_bin: str | None
) -> tuple[dict[str, str], bool]:
    """Run nm and readelf to extract defined symbols and check for .heap section."""
    proc = subprocess.run(  # noqa: S603  # trusted tool binary
        [nm_bin, "-n", str(elf_path)],
        capture_output=True,
        text=True,
        check=True,
    )
    symbols = parse_nm_symbols(proc.stdout)
    has_heap = _run_readelf_heap_check(readelf_bin, elf_path)
    return symbols, has_heap


def _load_map_info(
    map_path: pathlib.Path | None,
    has_heap: bool,
    repo_root: pathlib.Path | None = None,
) -> tuple[dict[str, Any], bool]:
    """Parse map file if present, updating heap flag."""
    map_info: dict[str, Any] = {
        "live_archive_members": {},
        "discarded_archive_members": {},
        "symbol_providers": {},
        "has_heap_section": False,
    }
    if map_path and map_path.is_file():
        map_content = map_path.read_text(encoding="utf-8", errors="replace")
        map_info = parse_map_file(map_content, map_dir=map_path.parent, repo_root=repo_root)
        if map_info["has_heap_section"]:
            has_heap = True
    return map_info, has_heap
