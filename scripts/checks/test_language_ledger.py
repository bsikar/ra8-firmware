#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit tests for scripts/checks/check_language_ledger.py."""

from __future__ import annotations

import io
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_language_ledger as ledger

TEST_ALLOWLIST_REL = "test_allowlist.txt"

_EXIT_OK = 0
_EXIT_FAIL = 1
_EXIT_FATAL = 2


def _expect(cond: bool, msg: str) -> None:
    """Raise AssertionError when ``cond`` is false."""
    if not cond:
        raise AssertionError(msg)


def _expect_eq(actual: object, expected: object, note: str = "") -> None:
    """Raise AssertionError when ``actual != expected``."""
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        if note:
            msg = f"{msg} ({note})"
        raise AssertionError(msg)


def _expect_in(needle: str, haystack: str) -> None:
    """Raise AssertionError when ``needle`` is missing from ``haystack``."""
    if needle not in haystack:
        msg = f"expected {needle!r} in {haystack!r}"
        raise AssertionError(msg)


def _write(path: Path, content: str = "// fixture\n") -> None:
    """Create parent directories and write UTF-8 text."""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def _git(root: Path, *args: str) -> str:
    """Run git in a temporary fixture repo and return stdout."""
    proc = subprocess.run(  # noqa: S603 -- trusted: fixed git argv in test fixture
        ["git", *args],  # noqa: S607 -- trusted: git from PATH
        cwd=root,
        check=True,
        capture_output=True,
        text=True,
    )
    return proc.stdout.strip()


def _init_fixture_repo(root: Path) -> str:
    """Create a synthetic git repository with initial first-party C/Zig files."""
    _git(root, "init", "-b", "dev")
    _git(root, "config", "user.name", "RA8 Test")
    _git(root, "config", "user.email", "test@example.com")
    _write(root / "libs/core/fw_core/src/core.c", "void core_fn(void) {}\n")
    _write(root / "libs/core/fw_core/inc/core.h", "#pragma once\n")
    _write(root / "libs/ra8_zig/src/main.zig", "pub fn ok() void {}\n")
    _write(root / "apps/shared_libs/third_party/miniz/miniz.c", "int mz(void) { return 0; }\n")
    _git(root, "add", ".")
    _git(root, "commit", "-m", "initial")
    return _git(root, "rev-parse", "HEAD")


def _run_cli(argv: list[str]) -> tuple[int, str, str]:
    """Run ledger.main(argv) capturing stdout and stderr."""
    out_buf = io.StringIO()
    err_buf = io.StringIO()
    with patch.object(sys, "stdout", out_buf), patch.object(sys, "stderr", err_buf):
        rc = ledger.main(argv)
    return rc, out_buf.getvalue(), err_buf.getvalue()


class LanguageLedgerTests(unittest.TestCase):
    """Test positive, negative, and edge cases for the shrinking language ledger."""

    def setUp(self) -> None:
        """Create an isolated temporary git repository."""
        self._tmp = tempfile.TemporaryDirectory(prefix="lang-ledger-test-")
        self.root = Path(self._tmp.name)
        self.base_sha = _init_fixture_repo(self.root)
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        _git(self.root, "add", TEST_ALLOWLIST_REL)
        _git(self.root, "commit", "-m", "seed allowlist")
        self.seeded_sha = _git(self.root, "rev-parse", "HEAD")

    def tearDown(self) -> None:
        """Clean up temporary fixture."""
        self._tmp.cleanup()

    def test_clean_allowlist_passes(self) -> None:
        """Clean working tree matching base allowlist passes."""
        rc, out, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                self.seeded_sha,
            ]
        )
        _expect_eq(rc, _EXIT_OK, err)
        _expect_in("2 allowlisted non-Zig files", out)
        _expect_in("+0 added, -0 removed", out)

    def test_initial_seed_when_base_predates_allowlist(self) -> None:
        """Base commit without the allowlist file is treated as initial seed."""
        rc, out, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                self.base_sha,
            ]
        )
        _expect_eq(rc, _EXIT_OK, err)
        _expect_in("initial seed", out)

    def test_shrinking_allowlist_passes(self) -> None:
        """Removing a first-party C file and shrinking the allowlist passes."""
        (self.root / "libs/core/fw_core/src/core.c").unlink()
        rc, out, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        _expect_in("1 entries; +0, -1", out)

        rc, out, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                self.seeded_sha,
            ]
        )
        _expect_eq(rc, _EXIT_OK, err)
        _expect_in("+0 added, -1 removed", out)

    def test_unallowlisted_non_zig_files_fail(self) -> None:
        """Adding any un-allowlisted first-party non-Zig file (untracked or tracked) fails."""
        for ext in ledger.NON_ZIG_SUFFIXES:
            with self.subTest(ext=ext):
                candidate = self.root / f"libs/ra8_new/src/new_file{ext}"
                _write(candidate)
                rc, _, err = _run_cli(
                    [
                        "--repo-root",
                        str(self.root),
                        "--allowlist",
                        TEST_ALLOWLIST_REL,
                        "--base",
                        self.seeded_sha,
                    ]
                )
                _expect_eq(rc, _EXIT_FAIL)
                _expect_in("un-allowlisted", err)
                _expect_in(f"libs/ra8_new/src/new_file{ext}", err)
                candidate.unlink()

    def test_tracked_unallowlisted_c_file_fails(self) -> None:
        """Adding and committing a C file without allowlisting fails."""
        _write(self.root / "tools/new_tool/main.c", "int main(void) { return 0; }\n")
        _git(self.root, "add", "tools/new_tool/main.c")
        rc, _, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                self.seeded_sha,
            ]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("tools/new_tool/main.c", err)

    def test_adding_allowlist_entry_fails_shrinks_only(self) -> None:
        """Adding a new C file and updating the allowlist fails shrinks-only vs base."""
        _write(self.root / "libs/core/fw_core/src/extra.c", "void extra(void) {}\n")
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)

        rc, _, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                self.seeded_sha,
            ]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("shrinks-only rule violated", err)
        _expect_in("libs/core/fw_core/src/extra.c", err)

    def test_stale_allowlist_entry_fails(self) -> None:
        """Deleting a C file while leaving it in the allowlist fails cleanly."""
        (self.root / "libs/core/fw_core/src/core.c").unlink()
        rc, _, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                self.seeded_sha,
            ]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("stale entry/entries", err)
        _expect_in("libs/core/fw_core/src/core.c", err)
        _expect_in("--update", err)

    def test_exclusions_and_zig_files_allowed(self) -> None:
        """Zig files, third-party, vendor, external, and build outputs are allowed."""
        _write(self.root / "libs/core/fw_core/src/new_impl.zig", "pub fn f() void {}\n")
        _write(self.root / "libs/third_party/foo/foo.c", "int f(void) { return 0; }\n")
        _write(self.root / "apps/shared_libs/third_party/bar/bar.cpp", "int b() { return 0; }\n")
        _write(self.root / "tools/some_tool/vendor/v.c", "int v(void) { return 0; }\n")
        _write(self.root / "libs/external/ext.h", "#pragma once\n")
        _write(self.root / "build-host/generated.c", "int g(void) { return 0; }\n")
        _write(self.root / "examples/ek_ra8d2/demo/build/gen.c", "int g2(void) { return 0; }\n")
        _write(self.root / "apps/host/t/.zig-cache/tmp.c", "int z(void) { return 0; }\n")
        _write(self.root / "zig-out/out.c", "int o(void) { return 0; }\n")

        rc, _, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                self.seeded_sha,
            ]
        )
        _expect_eq(rc, _EXIT_OK, err)

    def test_vendor_substring_in_first_party_name_not_excluded(self) -> None:
        """A first-party directory like usb_printer_vendor is NOT excluded."""
        _write(self.root / "examples/ek_ra8d2/usb_printer_vendor/src/main.c", "void m(void) {}\n")
        rc, _, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                self.seeded_sha,
            ]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("examples/ek_ra8d2/usb_printer_vendor/src/main.c", err)

    def test_malformed_allowlist_and_bad_base_ref(self) -> None:
        """Duplicate, unsorted, or invalid allowlist entries and bad base refs fail fatal (2)."""
        allow_path = self.root / TEST_ALLOWLIST_REL
        allow_path.write_text(
            "libs/core/fw_core/src/core.c\nlibs/core/fw_core/inc/core.h\n",
            encoding="utf-8",
        )
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--no-base"]
        )
        _expect_eq(rc, _EXIT_FATAL)
        _expect_in("not sorted", err)

        allow_path.write_text(
            "libs/core/fw_core/inc/core.h\nlibs/core/fw_core/inc/core.h\n",
            encoding="utf-8",
        )
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--no-base"]
        )
        _expect_eq(rc, _EXIT_FATAL)
        _expect_in("duplicate", err)

        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        rc, _, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--base",
                "nonexistent-ref-xyz",
            ]
        )
        _expect_eq(rc, _EXIT_FATAL)
        _expect_in("does not resolve", err)

    def test_one_to_one_header_rename_passes_vs_base(self) -> None:
        """A 1-to-1 same-suffix git rename (even with edits) passes --base."""
        _write(
            self.root / "libs/core/fw_core/inc/core.h",
            "#pragma once\n"
            "void fw_core_init(void);\n"
            "void fw_core_deinit(void);\n"
            "int fw_core_ping(int x);\n",
        )
        _git(self.root, "add", "libs/core/fw_core/inc/core.h")
        _git(self.root, "commit", "-m", "expand core.h before rename")
        sha_before = _git(self.root, "rev-parse", "HEAD")

        (self.root / "libs/core/fw_core/inc").mkdir(parents=True, exist_ok=True)
        _git(self.root, "mv", "libs/core/fw_core/inc/core.h", "libs/core/fw_core/inc/fw_core.h")
        # Modify one line (>50% similarity) as in RA8FW-301 symbol renames.
        _write(
            self.root / "libs/core/fw_core/inc/fw_core.h",
            "#pragma once\n"
            "void fw_core_init(void);\n"
            "void fw_core_deinit(void);\n"
            "int fw_core_ping(int x);\n",
        )
        _git(self.root, "add", "libs/core/fw_core/inc/fw_core.h")
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)

        rc, out, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--base", sha_before]
        )
        _expect_eq(rc, _EXIT_OK, err)
        _expect_in("1 renamed", out)

    def test_split_copy_and_cross_extension_and_new_file_still_fail(self) -> None:
        """Copies/splits (1->2), cross-extension renames (.h->.c), and net-new files fail."""
        # 1->2 copy/split alongside a rename: copy fails shrinks-only on the extra entry.
        _write(
            self.root / "libs/core/fw_core/inc/core.h",
            "#pragma once\nvoid a(void);\nvoid b(void);\nvoid c(void);\n",
        )
        _git(self.root, "add", "libs/core/fw_core/inc/core.h")
        _git(self.root, "commit", "-m", "seed header")
        sha_before = _git(self.root, "rev-parse", "HEAD")

        (self.root / "libs/core/fw_core/inc").mkdir(parents=True, exist_ok=True)
        _git(self.root, "mv", "libs/core/fw_core/inc/core.h", "libs/core/fw_core/inc/fw_core.h")
        _write(
            self.root / "libs/core/fw_core/inc/fw_core_copy.h",
            "#pragma once\nvoid a(void);\nvoid b(void);\nvoid c(void);\n",
        )
        _git(self.root, "add", "libs/core/fw_core/inc/fw_core_copy.h")
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--base", sha_before]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("shrinks-only rule violated", err)

        # Cross-extension rename (.h -> .c) must fail shrinks-only.
        _git(self.root, "reset", "--hard", sha_before)
        _git(self.root, "clean", "-fd")
        _git(self.root, "mv", "libs/core/fw_core/inc/core.h", "libs/core/fw_core/inc/core.c")
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--base", sha_before]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("libs/core/fw_core/inc/core.c", err)

        # Net-new non-Zig file without removal fails.
        _git(self.root, "reset", "--hard", sha_before)
        _git(self.root, "clean", "-fd")
        _write(self.root / "libs/core/fw_core/inc/brand_new.h", "#pragma once\n")
        _git(self.root, "add", "libs/core/fw_core/inc/brand_new.h")
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--base", sha_before]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("libs/core/fw_core/inc/brand_new.h", err)

    def test_zero_cap_locks_pure_zig_cutoff(self) -> None:
        """With --max-entries 0, any allowlisted non-Zig file fails and 0 passes."""
        rc, _, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--no-base",
                "--max-entries",
                "0",
            ]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("pure-Zig cutoff cap exceeded", err)

        (self.root / "libs/core/fw_core/src/core.c").unlink()
        (self.root / "libs/core/fw_core/inc/core.h").unlink()
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        rc, out, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--no-base",
                "--max-entries",
                "0",
            ]
        )
        _expect_eq(rc, _EXIT_OK, err)
        _expect_in("0 allowlisted non-Zig files", out)

    def test_template_headers_and_sources_are_forbidden(self) -> None:
        """First-party .h.in and .c.in templates are tracked and rejected at cap 0."""
        _write(self.root / "libs/core/fw_core/inc/legacy.h.in", "#pragma once\nvoid f(void);\n")
        _write(self.root / "libs/core/fw_core/src/legacy.c.in", "void f(void) {}\n")
        _git(self.root, "add", "libs/core/fw_core/inc/legacy.h.in", "libs/core/fw_core/src/legacy.c.in")

        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--no-base"]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("libs/core/fw_core/inc/legacy.h.in", err)
        _expect_in("libs/core/fw_core/src/legacy.c.in", err)

        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        rc, out, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--no-base"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        _expect_in(".h.in:1", out)
        _expect_in(".c.in:1", out)

        rc, _, err = _run_cli(
            [
                "--repo-root",
                str(self.root),
                "--allowlist",
                TEST_ALLOWLIST_REL,
                "--no-base",
                "--max-entries",
                "0",
            ]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("pure-Zig cutoff cap exceeded", err)

        # Cross-extension template rename (.h.in -> .c.in) must not pass as same-suffix.
        _git(self.root, "add", TEST_ALLOWLIST_REL)
        _git(self.root, "commit", "-m", "seed templates")
        sha_tpl = _git(self.root, "rev-parse", "HEAD")
        _git(self.root, "mv", "libs/core/fw_core/inc/legacy.h.in", "libs/core/fw_core/inc/legacy.c.in")
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--update"]
        )
        _expect_eq(rc, _EXIT_OK, err)
        rc, _, err = _run_cli(
            ["--repo-root", str(self.root), "--allowlist", TEST_ALLOWLIST_REL, "--base", sha_tpl]
        )
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("libs/core/fw_core/inc/legacy.c.in", err)

    def test_missing_default_allowlist_enforces_zero(self) -> None:
        """Without --allowlist, no file is required and any non-Zig file fails."""
        rc, _, err = _run_cli(["--repo-root", str(self.root), "--no-base"])
        _expect_eq(rc, _EXIT_FAIL)
        _expect_in("un-allowlisted", err)

        (self.root / "libs/core/fw_core/src/core.c").unlink()
        (self.root / "libs/core/fw_core/inc/core.h").unlink()
        rc, out, err = _run_cli(["--repo-root", str(self.root), "--base", self.base_sha])
        _expect_eq(rc, _EXIT_OK, err)
        _expect_in("0 allowlisted non-Zig files", out)
        _expect_in("pure-Zig lock", out)


if __name__ == "__main__":
    unittest.main()
