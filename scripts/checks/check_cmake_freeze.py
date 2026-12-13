#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""RA8FW-1503: CMake freeze gate blocking new CMake files and non-shrinking edits.

Permits CMake deletions and shrink-only removals (such as removing migrated `.c`
sources from `CMakeLists.txt` or `cmake/*.cmake` during Wave 3 migrations), while
failing on any newly introduced CMake file, net line growth, or added CMake
target/source registration. Use `--strict` post-cutover to forbid all non-delete
CMake changes.

Usage:
    check_cmake_freeze.py [--base origin/dev] [--head HEAD] [--strict]
    check_cmake_freeze.py --selftest
"""

from __future__ import annotations

import argparse
import pathlib
import re
import shutil
import subprocess
import sys

_CMAKE_BASENAMES = frozenset({"CMakeLists.txt", "CMakePresets.json", ".cmake-format.yaml"})
_MIN_STATUS_PARTS = 2
_DISALLOWED_ADDED_CONSTRUCT_RE = re.compile(
    r"\b(?:add_library|add_executable|add_subdirectory|ra8_add_app|ra8_add_test|"
    r"target_sources|target_link_libraries|file\s*\(\s*GLOB)\b",
    re.IGNORECASE,
)


def is_cmake_path(rel_path: str) -> bool:
    """Return True if a repo-relative path belongs to CMake build configuration."""
    p = pathlib.PurePosixPath(rel_path)
    return p.name in _CMAKE_BASENAMES or p.suffix == ".cmake"


def _check_modified_patch(rel_path: str, patch: str) -> list[str]:
    """Validate one modified CMake file's unified diff allows only shrink edits."""
    errors: list[str] = []
    added_nonempty = 0
    removed_nonempty = 0
    for diff_line in patch.splitlines():
        if diff_line.startswith(("+++", "---", "@@")):
            continue
        if diff_line.startswith("+"):
            body = diff_line[1:].strip()
            if not body or body.startswith("#"):
                continue
            added_nonempty += 1
            if _DISALLOWED_ADDED_CONSTRUCT_RE.search(body):
                errors.append(
                    f"CMake freeze: added CMake target/source construct in {rel_path}: {body}"
                )
        elif diff_line.startswith("-"):
            body = diff_line[1:].strip()
            if body and not body.startswith("#"):
                removed_nonempty += 1
    if added_nonempty > removed_nonempty:
        errors.append(
            f"CMake freeze: net CMake growth in {rel_path} "
            f"(+{added_nonempty}/-{removed_nonempty} non-comment lines)"
        )
    return errors


def check_patch_changes(
    name_status_lines: list[str],
    patches_by_path: dict[str, str],
    *,
    strict: bool = False,
) -> list[str]:
    """Validate changed CMake paths and per-file unified diff text."""
    errors: list[str] = []
    for raw in name_status_lines:
        line = raw.strip()
        if not line:
            continue
        parts = line.split("\t")
        status, rel_path = parts[0], parts[-1]
        if not is_cmake_path(rel_path) or status.startswith("D"):
            continue
        if status.startswith(("A", "C", "R")):
            errors.append(f"CMake freeze: new/copied/renamed CMake file disallowed: {rel_path}")
            continue
        if strict:
            errors.append(f"CMake freeze (--strict): CMake modification disallowed: {rel_path}")
            continue
        errors.extend(_check_modified_patch(rel_path, patches_by_path.get(rel_path, "")))
    return errors


def _git_output(repo_root: pathlib.Path, args: list[str]) -> str:
    """Run a trusted read-only git query in `repo_root`."""
    git_bin = shutil.which("git")
    if not git_bin:
        msg = "git binary not found on PATH"
        raise RuntimeError(msg)
    proc = subprocess.run(  # noqa: S603 -- fixed git subcommand arguments with resolved path
        [git_bin, "-C", str(repo_root), *args],
        capture_output=True,
        text=True,
        check=True,
    )
    return proc.stdout


def check_repo_diff(
    repo_root: pathlib.Path,
    base_ref: str,
    head_ref: str,
    *,
    strict: bool = False,
) -> list[str]:
    """Inspect `git diff base...head` for forbidden CMake additions."""
    diff_range = f"{base_ref}...{head_ref}"
    status_out = _git_output(repo_root, ["diff", "--name-status", diff_range])
    patches: dict[str, str] = {}
    for line in status_out.splitlines():
        parts = line.strip().split("\t")
        if len(parts) < _MIN_STATUS_PARTS:
            continue
        status, rel_path = parts[0], parts[-1]
        if is_cmake_path(rel_path) and status.startswith("M"):
            patches[rel_path] = _git_output(repo_root, ["diff", diff_range, "--", rel_path])
    return check_patch_changes(status_out.splitlines(), patches, strict=strict)


def _require(cond: object, message: str) -> None:
    """Assert-equivalent helper compliant with S101 for self-tests."""
    if not cond:
        raise AssertionError(message)


def run_selftest() -> int:
    """Verify freeze gate accepts shrink/deletes and rejects new/growing CMake edits."""
    _require(is_cmake_path("libs/foo/CMakeLists.txt"), "expected CMakeLists.txt match")
    _require(is_cmake_path("cmake/ra8_app/sources.cmake"), "expected .cmake match")
    _require(not is_cmake_path("libs/foo/build.zig"), "unexpected .zig match")

    _require(
        check_patch_changes(["D\tlibs/ra8_foo/CMakeLists.txt"], {}) == [],
        "CMake deletion must pass",
    )

    shrink_patch = "@@ -10,3 +10,1 @@\n-  src/old_c_driver.c\n-  src/other.c\n+  src/other_only.c\n"
    _require(
        check_patch_changes(
            ["M\tlibs/ra8_hal/CMakeLists.txt"],
            {"libs/ra8_hal/CMakeLists.txt": shrink_patch},
        )
        == [],
        "shrink-only CMake edit must pass in non-strict mode",
    )
    _require(
        len(
            check_patch_changes(
                ["M\tlibs/ra8_hal/CMakeLists.txt"],
                {"libs/ra8_hal/CMakeLists.txt": shrink_patch},
                strict=True,
            )
        )
        == 1,
        "strict mode must reject CMake modifications",
    )

    _require(
        len(check_patch_changes(["A\texamples/new_app/CMakeLists.txt"], {})) == 1,
        "new CMake file must fail",
    )
    add_target_patch = "@@ -5,1 +5,3 @@\n+add_executable(foo foo.c)\n"
    errs = check_patch_changes(
        ["M\tCMakeLists.txt"],
        {"CMakeLists.txt": add_target_patch},
    )
    _require(len(errs) >= 1, "added CMake target must fail")

    print("check_cmake_freeze.py: --selftest OK (freeze rules verified)")
    return 0


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for the CMake freeze gate."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default="origin/dev", help="Base git ref for diff")
    parser.add_argument("--head", default="HEAD", help="Head git ref for diff")
    parser.add_argument("--repo", type=pathlib.Path, default=pathlib.Path())
    parser.add_argument("--strict", action="store_true", help="Reject all non-delete CMake edits")
    parser.add_argument("--selftest", action="store_true", help="Run built-in unit self-tests")
    args = parser.parse_args(argv)

    if args.selftest:
        return run_selftest()

    errors = check_repo_diff(args.repo, args.base, args.head, strict=args.strict)
    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1
    print(f"check_cmake_freeze.py: OK ({args.base}...{args.head})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
