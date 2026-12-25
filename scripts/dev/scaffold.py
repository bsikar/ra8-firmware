#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Scaffold a new pure-Zig app, host tool, library, example, or shared lib."""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
PROJECT_NAME_RE = re.compile(r"^[a-z][a-z0-9_]*$")
SCAFFOLD_TYPES = ("app", "host", "lib", "example", "shared_lib")
EXPECTED_FILE_COUNT = 16
SCAFFOLD_RECIPES = (
    "apps::board::new",
    "apps::host::new",
    "libs::new",
    "examples::new",
    "apps::shared::new",
)

_LIB_SRC_TMPL = """//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! {desc}

/// Initialize {name} state.
pub fn init() void {{}}
"""

_SHARED_BUILD_ZIG_TMPL = """//! SPDX-License-Identifier: MIT
const std = @import("std");

pub fn build(b: *std.Build) void {{
    const target = b.standardTargetOptions(.{{}});
    const optimize = b.standardOptimizeOption(.{{}});
    _ = b.addModule("{name}", .{{
        .root_source_file = b.path("src/{name}.zig"),
        .target = target,
        .optimize = optimize,
    }});
}}
"""

_HOST_BUILD_ZIG_TMPL = """//! SPDX-License-Identifier: MIT
const std = @import("std");

pub fn build(b: *std.Build) void {{
    const exe = b.addExecutable(.{{
        .name = "{name}",
        .root_module = b.createModule(.{{
            .root_source_file = b.path("src/main.zig"),
            .target = b.graph.host,
            .optimize = b.standardOptimizeOption(.{{}}),
        }}),
    }});
    b.installArtifact(exe);
}}
"""

_HOST_MAIN_TMPL = """//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! {desc}

const std = @import("std");
const lib = @import("{name}.zig");

pub fn main() !void {{
    lib.init();
    std.debug.print("Hello from {name}!\\n", .{{}});
}}
"""

_HOST_TEST_TMPL = """//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for {name}

const std = @import("std");
const lib = @import("../src/{name}.zig");

test "{name} init runs" {{
    lib.init();
    try std.testing.expect(true);
}}
"""

_FW_APP_ZON_TMPL = """.{{
    .name = "{name}",
    .stack_bytes = 2200,
    .description = "{desc}",
    // .libs = .{{"my_lib"}},
}}
"""

_FW_MAIN_TMPL = """//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! {desc}

const app = @import("{name}.zig");

pub export fn main() callconv(.c) void {{
    app.init();
    while (true) {{
        asm volatile ("wfi");
    }}
}}
"""


ZIG_FMT_TIMEOUT_SECONDS = 30


def _format_zig(path: Path) -> None:
    if path.suffix != ".zig":
        return
    zig_bin = shutil.which("zig")
    if zig_bin is None:
        return
    try:
        subprocess.run(  # noqa: S603 -- fixed zig fmt invocation on generated file
            [zig_bin, "fmt", str(path)],
            capture_output=True,
            check=False,
            timeout=ZIG_FMT_TIMEOUT_SECONDS,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        print(f"Warning: zig fmt skipped for {path}: {exc}", file=sys.stderr)


def create_file(path: Path, content: str) -> None:
    """Create ``path`` with ``content`` if it does not already exist."""
    if path.is_symlink() or path.exists():
        print(f"Skipped: {path} (already exists)")
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    flags = os.O_CREAT | os.O_EXCL | os.O_WRONLY | getattr(os, "O_NOFOLLOW", 0)
    try:
        fd = os.open(path, flags, 0o644)
    except FileExistsError:
        print(f"Skipped: {path} (already exists)")
        return
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(content.lstrip())
    _format_zig(path)
    print(f"Created: {path}")


def scaffold_lib(repo_root: Path, name: str) -> None:
    """Create a reusable first-party library skeleton."""
    lib_dir = repo_root / "libs" / name
    desc = f"Library: {name}"
    create_file(lib_dir / "build.zig", _SHARED_BUILD_ZIG_TMPL.format(name=name, desc=desc))
    create_file(lib_dir / "src" / f"{name}.zig", _LIB_SRC_TMPL.format(name=name, desc=desc))
    test_src = _HOST_TEST_TMPL.format(name=name, desc=desc)
    create_file(lib_dir / "tests" / f"{name}_test.zig", test_src)
    print(
        f"\nLibrary {name} scaffolded! You can now depend on it using "
        f'.libs = .{{ "{name}" }} in an app\'s app.zon.'
    )


def scaffold_shared_lib(repo_root: Path, name: str) -> None:
    """Create an application-scoped shared-library skeleton."""
    app_dir = repo_root / "apps" / "shared_libs" / name
    desc = f"Shared Library: {name}"
    create_file(app_dir / "build.zig", _SHARED_BUILD_ZIG_TMPL.format(name=name, desc=desc))
    create_file(app_dir / "src" / f"{name}.zig", _LIB_SRC_TMPL.format(name=name, desc=desc))
    test_src = _HOST_TEST_TMPL.format(name=name, desc=desc)
    create_file(app_dir / "tests" / f"{name}_test.zig", test_src)
    print(f"\nProject {name} scaffolded at {app_dir}!")


def scaffold_host_app(repo_root: Path, name: str) -> None:
    """Create a host-application skeleton and its unit test."""
    app_dir = repo_root / "apps" / "host" / name
    desc = f"Host App: {name}"
    create_file(app_dir / "build.zig", _HOST_BUILD_ZIG_TMPL.format(name=name, desc=desc))
    create_file(app_dir / "src" / "main.zig", _HOST_MAIN_TMPL.format(name=name, desc=desc))
    create_file(app_dir / "src" / f"{name}.zig", _LIB_SRC_TMPL.format(name=name, desc=desc))
    test_src = _HOST_TEST_TMPL.format(name=name, desc=desc)
    create_file(app_dir / "tests" / f"{name}_test.zig", test_src)
    print(f"\nProject {name} scaffolded at {app_dir}!")


def scaffold_firmware_app(repo_root: Path, app_type: str, name: str) -> None:
    """Create a board application or firmware-example skeleton."""
    if app_type == "example":
        app_dir = repo_root / "examples" / "ek_ra8d2" / "hw_pending" / name
        desc = f"Example: {name}"
    else:
        app_dir = repo_root / "apps" / "board" / "stand_alone" / name
        desc = f"Standalone App: {name}"

    create_file(app_dir / "app.zon", _FW_APP_ZON_TMPL.format(name=name, desc=desc))
    create_file(app_dir / "src" / "main.zig", _FW_MAIN_TMPL.format(name=name, desc=desc))
    create_file(app_dir / "src" / f"{name}.zig", _LIB_SRC_TMPL.format(name=name, desc=desc))
    print(f"\nProject {name} scaffolded at {app_dir}!")


def scaffold_project(repo_root: Path, project_type: str, name: str) -> None:
    """Dispatch scaffolding for ``project_type`` and ``name``."""
    if project_type == "lib":
        scaffold_lib(repo_root, name)
    elif project_type == "shared_lib":
        scaffold_shared_lib(repo_root, name)
    elif project_type == "host":
        scaffold_host_app(repo_root, name)
    else:
        scaffold_firmware_app(repo_root, project_type, name)


def _name_template_selftest() -> list[str]:
    good_names = ("reader", "ra8_demo", "app2")
    bad_names = ("", "../escape", "two-words", "Upper", "2fast", "name/path", "space name")
    failures = [f"valid name rejected: {g}" for g in good_names if not PROJECT_NAME_RE.match(g)]
    failures.extend(f"unsafe name accepted: {b}" for b in bad_names if PROJECT_NAME_RE.match(b))
    return failures


def _tree_selftest() -> list[str]:
    failures: list[str] = []
    with tempfile.TemporaryDirectory(prefix="ra8-scaffold-") as td:
        tmp_root = Path(td)
        for kind in SCAFFOLD_TYPES:
            scaffold_project(tmp_root, kind, f"probe_{kind}")
        generated = sorted(p for p in tmp_root.rglob("*") if p.is_file())
        if len(generated) != EXPECTED_FILE_COUNT:
            failures.append(f"expected {EXPECTED_FILE_COUNT} generated files, got {len(generated)}")
        failures.extend(
            f"unexpected C/header file generated: {path}"
            for path in generated
            if path.suffix in {".c", ".h"}
        )
        zig_bin = shutil.which("zig")
        zig_files = [str(p) for p in generated if p.suffix == ".zig"]
        if zig_bin is not None and zig_files:
            try:
                res = subprocess.run(  # noqa: S603 -- fixed zig fmt check on generated files
                    [zig_bin, "fmt", "--check", *zig_files],
                    capture_output=True,
                    text=True,
                    check=False,
                    timeout=ZIG_FMT_TIMEOUT_SECONDS,
                )
            except (OSError, subprocess.TimeoutExpired) as exc:
                failures.append(f"zig fmt --check failed to execute: {exc}")
            else:
                if res.returncode != 0:
                    failures.append("generated Zig templates are not zig-formatted")
    return failures


def _create_file_selftest() -> list[str]:
    failures: list[str] = []
    with tempfile.TemporaryDirectory(prefix="ra8-scaffold-guard-") as td:
        tmp_root = Path(td)
        existing = tmp_root / "existing.txt"
        existing.write_text("keep", encoding="utf-8")
        create_file(existing, "overwrite")
        if existing.read_text(encoding="utf-8") != "keep":
            failures.append("create_file overwrote an existing regular file")
        outside = tmp_root / "outside.txt"
        dangling = tmp_root / "dangling.txt"
        dangling.symlink_to(outside)
        create_file(dangling, "clobber")
        if outside.exists():
            failures.append("create_file followed a dangling symlink")
    return failures


def selftest() -> int:
    """Validate project naming rules and pure-Zig scaffold generation."""
    failures = _name_template_selftest() + _tree_selftest() + _create_file_selftest()
    if failures:
        for failure in failures:
            print(f"selftest: scaffold.py FAIL: {failure}", file=sys.stderr)
        return 1
    print(
        "selftest: scaffold.py OK (3 valid names, 7 unsafe names, "
        f"pure-Zig templates, {len(SCAFFOLD_RECIPES)} Just recipes)"
    )
    return 0


def main(argv: list[str] | None = None) -> int:
    """CLI entry point for project scaffolding."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--selftest", action="store_true", help="validate scaffold templates")
    parser.add_argument("type", nargs="?", choices=SCAFFOLD_TYPES)
    parser.add_argument("name", nargs="?")
    args = parser.parse_args(argv)
    if args.selftest:
        return selftest()
    if args.type is None or args.name is None:
        parser.error("type and name are required unless --selftest is given")
    if not PROJECT_NAME_RE.match(args.name):
        print(
            f"error: invalid project name '{args.name}' (must match [a-z][a-z0-9_]*)",
            file=sys.stderr,
        )
        return 2
    scaffold_project(REPO_ROOT, args.type, args.name)
    return 0


if __name__ == "__main__":
    sys.exit(main())
