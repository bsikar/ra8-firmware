#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit and repository-integration tests for scripts/ci/select_affected.py."""

from __future__ import annotations

import json
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import select_affected
from dep_graph import RepoGraph, build_repo_graph

REAL_REPO_ROOT = Path(__file__).resolve().parents[2]


def _expect(cond: bool, msg: str) -> None:
    """Raise AssertionError when ``cond`` is false."""
    if not cond:
        raise AssertionError(msg)


def _expect_eq(actual: object, expected: object) -> None:
    """Raise AssertionError when ``actual != expected``."""
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


def _write_text(path: Path, content: str) -> None:
    """Create parent directories and write UTF-8 text."""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def _make_synthetic_repo(root: Path) -> None:
    """Populate a minimal pure-Zig synthetic repository tree for graph tests."""
    for app_name in ("blink", "widget_demo", "other_demo", "import_demo"):
        _write_text(
            root / f"examples/ek_ra8d2/{app_name}/verify.zon",
            '.{ .schema_version = 1, .shared = .{ .lanes = .{"ek-ra8d2"}, .mode = .alive }, .eil = .{ .enabled = true } }\n',
        )
    _write_text(
        root / "examples/fpb_ra8e1/blink_fpb_ra8e1/verify.zon",
        '.{ .schema_version = 1, .shared = .{ .lanes = .{"fpb-ra8e1"}, .mode = .alive }, .eil = .{ .enabled = true } }\n',
    )
    _write_text(
        root / "examples/fpb_ra4t1/blink_fpb_ra4t1/verify.zon",
        '.{ .schema_version = 1, .shared = .{ .lanes = .{"fpb-ra4t1"}, .mode = .alive }, .eil = .{ .enabled = true } }\n',
    )
    _write_text(root / "libs/leaf_a/src/leaf_a.zig", "pub fn value() u32 { return 1; }\n")
    _write_text(root / "libs/leaf_a/build.zig.zon", ".{ .name = .leaf_a, .dependencies = .{} }\n")
    _write_text(root / "libs/leaf_a/build.zig", "// leaf_a\n")

    _write_text(
        root / "libs/mid_b/src/mid_b.zig",
        'const leaf_a = @import("leaf_a");\npub fn value() u32 { return leaf_a.value(); }\n',
    )
    _write_text(
        root / "libs/mid_b/build.zig.zon",
        '.{ .name = .mid_b, .dependencies = .{ .leaf_a = .{ .path = "../leaf_a" } } }\n',
    )
    _write_text(root / "libs/mid_b/build.zig", "// mid_b\n")

    _write_text(root / "libs/leaf_c/src/leaf_c.zig", "pub const tag: u8 = 7;\n")
    _write_text(root / "libs/leaf_c/build.zig", "// leaf_c\n")
    _write_text(
        root / "libs/import_only_d/src/root.zig",
        'const leaf_c = @import("leaf_c");\npub const tag = leaf_c.tag;\n',
    )
    _write_text(root / "libs/import_only_d/build.zig", "// import_only_d\n")

    _write_text(root / "libs/boards/ra8_board_fpb_ra4t1/src/board.zig", "pub fn init() void {}\n")

    _write_text(
        root / "examples/ek_ra8d2/blink/app.zon",
        '.{ .name = "blink", .description = "Blink (RA8D2)" }\n',
    )
    _write_text(
        root / "examples/ek_ra8d2/hw_validated/hil/widget_demo/app.zon",
        '.{ .name = "widget_demo", .description = "Widget (demo)", .libs = .{"mid_b"} }\n',
    )
    _write_text(
        root / "examples/ek_ra8d2/hw_validated/hil/other_demo/app.zon",
        '.{ .name = "other_demo", .description = "Other" }\n',
    )
    _write_text(
        root / "examples/ek_ra8d2/hw_validated/hil/import_demo/app.zon",
        '.{ .name = "import_demo", .description = "Zig @import demo" }\n',
    )
    _write_text(
        root / "examples/ek_ra8d2/hw_validated/hil/import_demo/src/main.zig",
        'const helper = @import("helper.zig");\npub fn main() void { _ = helper.tag; }\n',
    )
    _write_text(
        root / "examples/ek_ra8d2/hw_validated/hil/import_demo/src/helper.zig",
        'const d = @import("import_only_d");\npub const tag = d.tag;\n',
    )
    _write_text(
        root / "examples/fpb_ra4t1/blink_fpb_ra4t1/app.zon",
        '.{ .name = "blink_fpb_ra4t1", .board = "fpb_ra4t1" }\n',
    )

    _write_text(root / "tests/build.zig", "// host tests\n")
    _write_text(
        root / "tests/unit/src/mid_b_helper.zig",
        'pub const mid_b = @import("mid_b");\n',
    )
    _write_text(
        root / "tests/unit/src/test_mid_b.zig",
        'const helper = @import("mid_b_helper.zig");\ntest "mid_b" { _ = helper.mid_b.value(); }\n',
    )
    _write_text(
        root / "tests/unit/src/test_unrelated.zig",
        'const std = @import("std");\ntest "unrelated" { _ = std; }\n',
    )


class SyntheticGraphTests(unittest.TestCase):
    """Tests against an isolated synthetic pure-Zig repository fixture."""

    def setUp(self) -> None:
        """Create a temporary synthetic repository graph."""
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        _make_synthetic_repo(self.root)
        self.graph: RepoGraph = build_repo_graph(self.root)

    def tearDown(self) -> None:
        """Remove the temporary repository."""
        self._tmp.cleanup()

    def test_docs_only_skip(self) -> None:
        """Documentation and metadata changes skip all CI suites."""
        plan = select_affected.plan_affected(
            self.graph,
            ["docs/ARCHITECTURE.md", "README.md", "CHANGELOG.md", "LICENSE.txt"],
        )
        _expect_eq(plan["mode"], "skip")
        _expect(not plan["run_host_tests"], "docs should not run host tests")
        _expect_eq(plan["host_targets"], [])
        _expect_eq(plan["test_regex"], "")
        for key in ("eil_ek_ra8d2", "eil_fpb_ra8e1", "eil_fpb_ra4t1"):
            _expect_eq(plan[key], {"run": False, "mode": "skip", "apps": []})

    def test_empty_changed_files_skip(self) -> None:
        """An empty change list results in skip."""
        plan = select_affected.plan_affected(self.graph, [])
        _expect_eq(plan["mode"], "skip")
        _expect(not plan["run_host_tests"], "empty changes should not run host tests")

    def test_conservative_full_fallbacks(self) -> None:
        """Infrastructure, build system, and unmapped paths force full CI."""
        full_paths = [
            "libs/core/fw_arch_armv8m/src/startup.zig",
            "libs/core/ra8_posix/src/host.zig",
            "config/ra8_config.zon",
            "build.zig",
            "build.zig.zon",
            "scripts/builders/all_examples.sh",
            "scripts/emu/smoke_apps.sh",
            "ci/ci-config.json",
            ".github/workflows/ci.yml",
            "just/apps.just",
            "justfile",
            "some/unmapped/file.txt",
        ]
        for path in full_paths:
            with self.subTest(path=path):
                plan = select_affected.plan_affected(self.graph, [path])
                _expect_eq(plan["mode"], "full")
                _expect(bool(plan["run_host_tests"]), f"{path} should run host tests")
                _expect_eq(plan["host_targets"], [])
                _expect_eq(plan["test_regex"], "")
                for key in ("eil_ek_ra8d2", "eil_fpb_ra8e1", "eil_fpb_ra4t1"):
                    _expect_eq(plan[key], {"run": True, "mode": "full", "apps": []})

    def test_transitive_rdeps_select_tests_and_examples(self) -> None:
        """Leaf lib changes propagate transitively through build.zig.zon and Zig @import."""
        plan = select_affected.plan_affected(self.graph, ["libs/leaf_a/src/leaf_a.zig"])
        _expect_eq(plan["mode"], "scoped")
        _expect(bool(plan["run_host_tests"]), "leaf_a should run host tests")
        _expect_eq(plan["host_targets"], ["leaf_a_zig_library", "mid_b_zig_library", "test_mid_b"])
        regex = str(plan["test_regex"])
        _expect_eq(regex, "^(leaf_a_zig_tests|mid_b_zig_tests|test_mid_b)$")
        _expect(re.search(regex, "leaf_a_zig_tests") is not None, "must match leaf_a_zig_tests")
        _expect(re.search(regex, "test_mid_b") is not None, "must match test_mid_b")
        _expect(re.search(regex, "test_unrelated") is None, "must not match test_unrelated")
        _expect_eq(
            plan["eil_ek_ra8d2"],
            {"run": True, "mode": "scoped", "apps": ["blink", "widget_demo"]},
        )
        _expect_eq(plan["eil_fpb_ra8e1"], {"run": False, "mode": "skip", "apps": []})
        _expect_eq(plan["eil_fpb_ra4t1"], {"run": False, "mode": "skip", "apps": []})

    def test_zig_import_without_zon_propagates_to_modules_and_examples(self) -> None:
        """Direct and relative Zig @import chains resolve without build.zig.zon edges."""
        plan = select_affected.plan_affected(self.graph, ["libs/leaf_c/src/leaf_c.zig"])
        _expect_eq(plan["mode"], "scoped")
        _expect_eq(
            plan["host_targets"],
            ["import_only_d_zig_library", "leaf_c_zig_library"],
        )
        _expect_eq(
            plan["eil_ek_ra8d2"],
            {"run": True, "mode": "scoped", "apps": ["blink", "import_demo"]},
        )

    def test_relative_zig_test_helper_selects_importing_test(self) -> None:
        """Editing a relative .zig helper imported by a test selects that test."""
        plan = select_affected.plan_affected(self.graph, ["tests/unit/src/mid_b_helper.zig"])
        _expect_eq(plan["mode"], "scoped")
        _expect_eq(plan["host_targets"], ["test_mid_b"])
        _expect_eq(plan["test_regex"], "^(test_mid_b)$")

    def test_board_only_skips_host_tests_and_other_boards(self) -> None:
        """Editing fpb-ra4t1 BSP runs only fpb-ra4t1 EIL and skips host tests."""
        plan = select_affected.plan_affected(self.graph, ["libs/boards/ra8_board_fpb_ra4t1/src/board.zig"])
        _expect_eq(plan["mode"], "scoped")
        _expect(not plan["run_host_tests"], "board-only change should skip host tests")
        _expect_eq(plan["host_targets"], [])
        _expect_eq(plan["eil_ek_ra8d2"], {"run": False, "mode": "skip", "apps": []})
        _expect_eq(plan["eil_fpb_ra8e1"], {"run": False, "mode": "skip", "apps": []})
        _expect_eq(
            plan["eil_fpb_ra4t1"],
            {"run": True, "mode": "scoped", "apps": ["blink_fpb_ra4t1"]},
        )

    def test_shared_test_harness_triggers_full_host_only(self) -> None:
        """Editing tests/build.zig forces full host tests without triggering EIL boards."""
        plan = select_affected.plan_affected(self.graph, ["tests/build.zig"])
        _expect_eq(plan["mode"], "scoped")
        _expect(bool(plan["run_host_tests"]), "tests/build.zig must run host tests")
        _expect_eq(plan["host_targets"], [])
        _expect_eq(plan["test_regex"], "")
        for key in ("eil_ek_ra8d2", "eil_fpb_ra8e1", "eil_fpb_ra4t1"):
            _expect_eq(plan[key], {"run": False, "mode": "skip", "apps": []})

    def test_regex_overflow_promotes_host_tests_to_full(self) -> None:
        """Exceeding MAX_SCOPED_TESTS falls back to full host tests."""
        orig_limit = select_affected.MAX_SCOPED_TESTS
        try:
            select_affected.MAX_SCOPED_TESTS = 2
            plan = select_affected.plan_affected(self.graph, ["libs/leaf_a/src/leaf_a.zig"])
            _expect(bool(plan["run_host_tests"]), "overflow should still run host tests")
            _expect_eq(plan["host_targets"], [])
            _expect_eq(plan["test_regex"], "")
        finally:
            select_affected.MAX_SCOPED_TESTS = orig_limit

    def test_cli_git_diff_mode(self) -> None:
        """Verify --base / --head CLI execution against a real git commit diff."""
        git_bin = shutil.which("git")
        _expect(git_bin is not None, "git executable required")
        if git_bin is None:
            return
        env_cmds = [
            [git_bin, "-C", str(self.root), "init"],
            [git_bin, "-C", str(self.root), "config", "user.name", "Test User"],
            [git_bin, "-C", str(self.root), "config", "user.email", "test@example.com"],
            [git_bin, "-C", str(self.root), "add", "."],
            [git_bin, "-C", str(self.root), "commit", "-m", "base"],
        ]
        timeout_s = 60
        for cmd in env_cmds:
            subprocess.run(cmd, check=True, capture_output=True, timeout=timeout_s)  # noqa: S603
        base_sha = subprocess.check_output(  # noqa: S603
            [git_bin, "-C", str(self.root), "rev-parse", "HEAD"], text=True, timeout=timeout_s
        ).strip()
        _write_text(
            self.root / "tests/unit/src/test_unrelated.zig",
            'const std = @import("std");\ntest "unrelated" { _ = std; } // edit\n',
        )
        subprocess.run(  # noqa: S603
            [git_bin, "-C", str(self.root), "commit", "-am", "edit"],
            check=True,
            capture_output=True,
            timeout=timeout_s,
        )
        out = subprocess.check_output(  # noqa: S603
            [
                sys.executable,
                str(Path(__file__).resolve().parent / "select_affected.py"),
                "--repo-root",
                str(self.root),
                "--base",
                base_sha,
                "--head",
                "HEAD",
            ],
            text=True,
            timeout=timeout_s,
        )
        plan = json.loads(out)
        _expect_eq(plan["mode"], "scoped")
        _expect_eq(plan["host_targets"], ["test_unrelated"])
        _expect_eq(plan["test_regex"], "^(test_unrelated)$")


class RealRepoGraphTests(unittest.TestCase):
    """Integration tests against the real ra8-firmware dependency graph."""

    graph: RepoGraph

    @classmethod
    def setUpClass(cls) -> None:
        """Build the dependency graph once for real-repo assertions."""
        cls.graph = build_repo_graph(REAL_REPO_ROOT)

    def test_license_doc_edit_stays_scoped(self) -> None:
        """Updating THIRD_PARTY_LICENSES.md does not force full CI on scoped PRs."""
        plan = select_affected.plan_affected(
            self.graph,
            [
                "libs/os/fw_widget/src/widget.zig",
                "THIRD_PARTY_LICENSES.md",
            ],
        )
        _expect_eq(plan["mode"], "scoped")

    def test_real_docs_only(self) -> None:
        """Docs-only changes skip host tests and all EIL boards on real repo."""
        plan = select_affected.plan_affected(
            self.graph, ["docs/TOOLCHAIN.md", "README.md", "CHANGELOG.md", "LICENSE.txt"]
        )
        _expect_eq(plan["mode"], "skip")
        _expect(not plan["run_host_tests"], "docs-only must skip host tests")

    def test_real_ra8_widget(self) -> None:
        """Editing libs/os/fw_widget scopes host tests and ek-ra8d2 EIL apps."""
        plan = select_affected.plan_affected(self.graph, ["libs/os/fw_widget/src/widget.zig"])
        _expect_eq(plan["mode"], "scoped")
        _expect(bool(plan["run_host_tests"]), "fw_widget must run host tests")
        raw_targets = plan["host_targets"]
        _expect(isinstance(raw_targets, list), "host_targets must be a list")
        if not isinstance(raw_targets, list):
            return
        targets = set(raw_targets)
        for expected in (
            "fw_widget_zig_library",
            "fw_translate_zig_library",
        ):
            _expect(expected in targets, f"missing expected target {expected}")
        regex = str(plan["test_regex"])
        re.compile(regex)
        for test_name in (
            "fw_widget_zig_tests",
            "fw_translate_zig_tests",
        ):
            _expect(re.search(regex, test_name) is not None, f"missing {test_name}")
        _expect_eq(
            plan["eil_ek_ra8d2"],
            {
                "run": True,
                "mode": "scoped",
                "apps": ["blink", "widget_app", "widget_app_demo"],
            },
        )
        _expect_eq(plan["eil_fpb_ra8e1"], {"run": False, "mode": "skip", "apps": []})
        _expect_eq(plan["eil_fpb_ra4t1"], {"run": False, "mode": "skip", "apps": []})

    def test_real_fpb_ra4t1_board(self) -> None:
        """Editing libs/boards/ra8_board_fpb_ra4t1 runs only eil_fpb_ra4t1."""
        plan = select_affected.plan_affected(
            self.graph, ["libs/boards/ra8_board_fpb_ra4t1/src/ra8_board_fpb_ra4t1.zig"]
        )
        _expect_eq(plan["mode"], "scoped")
        _expect(not plan["run_host_tests"], "fpb-ra4t1 BSP should skip host tests")
        _expect_eq(plan["eil_ek_ra8d2"], {"run": False, "mode": "skip", "apps": []})
        _expect_eq(plan["eil_fpb_ra8e1"], {"run": False, "mode": "skip", "apps": []})
        _expect_eq(
            plan["eil_fpb_ra4t1"],
            {"run": True, "mode": "scoped", "apps": ["blink_fpb_ra4t1"]},
        )

    def test_map_third_party_shared_lib_resolves_fw_modules(self) -> None:
        """Pure-Zig codec/image edits resolve to fw_ttf/fw_imgdec/fw_deflate."""
        for src in ("libs/codecs/fw_deflate/src/a.zig", "libs/codecs/fw_imgdec/src/a.zig"):
            plan = select_affected.plan_affected(self.graph, [src])
            _expect(bool(plan["run_host_tests"]), f"{src} must run host tests")
        ttf_plan = select_affected.plan_affected(self.graph, ["libs/codecs/fw_ttf/src/a.zig"])
        _expect_eq(ttf_plan["mode"], "scoped")
        _expect(bool(ttf_plan["run_host_tests"]), "fw_ttf must run host tests")
        targets = set(ttf_plan["host_targets"])
        _expect("fw_ttf_zig_library" in targets, "fw_ttf must select fw_ttf")

    def test_real_build_zig_full_fallback(self) -> None:
        """Editing build.zig triggers full mode across all suites."""
        plan = select_affected.plan_affected(self.graph, ["build.zig"])
        _expect_eq(plan["mode"], "full")
        _expect(bool(plan["run_host_tests"]), "build.zig edit must run host tests")
        _expect_eq(plan["host_targets"], [])
        _expect_eq(plan["test_regex"], "")
        for key in ("eil_ek_ra8d2", "eil_fpb_ra8e1", "eil_fpb_ra4t1"):
            _expect_eq(plan[key], {"run": True, "mode": "full", "apps": []})


if __name__ == "__main__":
    unittest.main()
