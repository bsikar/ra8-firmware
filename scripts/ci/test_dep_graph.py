#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Adversarial unit tests for scripts/ci/dep_graph.py."""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "scripts" / "ci"))

import dep_graph  # noqa: E402

MIN_LIVE_EXAMPLES = 10
MIN_LIVE_TESTS = 10


def _expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


class DepGraphAdversarialTests(unittest.TestCase):
    """Verify CRLF parsing, symlink containment, cycle safety, and ZON non-aliasing."""

    def test_crlf_manifests_and_smoke_parse_cleanly(self) -> None:
        """Windows CRLF line endings in app.zon, build.zig.zon, and verify.zon parse cleanly."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "libs" / "core" / "fw_core" / "src").mkdir(parents=True)
            (root / "libs" / "core" / "fw_core" / "build.zig").write_text("// build\r\n", encoding="utf-8")
            (root / "libs" / "os" / "fw_gfx" / "src").mkdir(parents=True)
            zon_crlf = (
                ".{\r\n"
                "  .dependencies = .{\r\n"
                '    .fw_core = .{ .path = "../../core/fw_core" },\r\n'
                "  },\r\n"
                "}\r\n"
            )
            (root / "libs" / "os" / "fw_gfx" / "build.zig.zon").write_text(zon_crlf, encoding="utf-8")
            ex_dir = root / "examples" / "ek_ra8d2" / "hw_validated" / "hil" / "demo"
            (ex_dir / "src").mkdir(parents=True)
            (ex_dir / "app.zon").write_text(
                '.{\r\n  .name = "demo",\r\n  .libs = .{ "fw_gfx" },\r\n}\r\n',
                encoding="utf-8",
            )
            (ex_dir / "verify.zon").write_text(
                '.{\r\n  .schema_version = 1,\r\n  .shared = .{ .lanes = .{"ek-ra8d2"}, .mode = .alive },\r\n  .eil = .{ .enabled = true },\r\n}\r\n',
                encoding="utf-8",
            )
            blink_dir = root / "examples" / "ek_ra8d2" / "blink"
            blink_dir.mkdir(parents=True)
            (blink_dir / "verify.zon").write_text(
                '.{\r\n  .schema_version = 1,\r\n  .shared = .{ .lanes = .{"ek-ra8d2"}, .mode = .alive },\r\n  .eil = .{ .enabled = true },\r\n}\r\n',
                encoding="utf-8",
            )

            graph = dep_graph.build_repo_graph(root)
            _expect("libs/core/fw_core" in graph.modules, "fw_core missing")
            _expect("libs/os/fw_gfx" in graph.modules, "fw_gfx missing")
            _expect(
                "libs/os/fw_gfx" in graph.module_rdeps.get("libs/core/fw_core", set()),
                "fw_gfx -> fw_core rdep missing",
            )
            _expect("demo" in graph.examples_by_name, "demo example missing")
            _expect(
                "libs/os/fw_gfx" in graph.examples_by_name["demo"].libs,
                "demo -> fw_gfx dep missing",
            )
            _expect(
                graph.smoke_apps["ek-ra8d2"] == ["blink", "demo"],
                f"unexpected CRLF smoke apps: {graph.smoke_apps['ek-ra8d2']}",
            )

    def test_symlink_and_parent_escape_blocked(self) -> None:
        """Symlinks and ../../ @imports pointing outside repo_root are never followed or aliased."""
        with tempfile.TemporaryDirectory() as outer:
            outer_dir = Path(outer)
            outside_pkg = outer_dir / "external" / "fw_core"
            outside_pkg.mkdir(parents=True)
            outside_zig = outer_dir / "external" / "secret.zig"
            outside_zig.write_text('const x = @import("fw_core");\n', encoding="utf-8")

            root = outer_dir / "repo"
            (root / "libs" / "core" / "fw_core").mkdir(parents=True)
            (root / "libs" / "fw_demo" / "src").mkdir(parents=True)
            (root / "libs" / "fw_demo" / "build.zig.zon").write_text(
                '.{ .dependencies = .{ .ext = .{ .path = "../../../external/fw_core" } } }\n',
                encoding="utf-8",
            )
            (root / "libs" / "fw_demo" / "src" / "main.zig").write_text(
                'const s = @import("../../../../external/secret.zig");\n',
                encoding="utf-8",
            )
            (root / "tests").mkdir(parents=True)
            (root / "tests" / "escape.zig").symlink_to(outside_zig)
            (root / "libs" / "escaped_lib").symlink_to(outside_pkg)

            graph = dep_graph.build_repo_graph(root)
            _expect("libs/escaped_lib" not in graph.modules, "escaped_lib symlink was included")
            _expect("escape" not in graph.test_targets, "escape symlink was included")
            _expect(
                "libs/fw_demo" not in graph.module_rdeps.get("libs/core/fw_core", set()),
                "external path aliased in-repo fw_core",
            )

    def test_cyclic_relative_zig_imports_terminate(self) -> None:
        """Mutually recursive relative @import cycles terminate cleanly."""
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "libs" / "core" / "fw_core").mkdir(parents=True)
            (root / "tests").mkdir(parents=True)
            (root / "tests" / "a.zig").write_text(
                'const b = @import("b_helper.zig");\nconst c = @import("fw_core");\n',
                encoding="utf-8",
            )
            (root / "tests" / "b_helper.zig").write_text(
                'const a = @import("a.zig");\n',
                encoding="utf-8",
            )
            graph = dep_graph.build_repo_graph(root)
            _expect("a" in graph.test_targets, "a missing")
            _expect(
                "libs/core/fw_core" in graph.test_targets["a"].modules,
                "a -> fw_core dep missing",
            )

    def test_live_repo_graph_non_empty(self) -> None:
        """Live repository dependency graph builds cleanly with modules and tests."""
        graph = dep_graph.build_repo_graph(REPO_ROOT)
        _expect("libs/core/fw_core" in graph.modules, "live fw_core missing")
        _expect(len(graph.examples_by_name) > MIN_LIVE_EXAMPLES, "too few live examples")
        _expect(len(graph.test_targets) > MIN_LIVE_TESTS, "too few live test targets")


if __name__ == "__main__":
    unittest.main()
