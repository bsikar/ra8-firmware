#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit and CLI integration tests for tests/shard_tests.py and tests/run_tests.sh."""

from __future__ import annotations

import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(TESTS_DIR))
import shard_tests  # noqa: E402

_MAX_TOTAL_SKEW = 2


def _expect(cond: bool, msg: str) -> None:
    """Raise AssertionError when ``cond`` is false."""
    if not cond:
        raise AssertionError(msg)


def _expect_eq(actual: object, expected: object) -> None:
    """Raise AssertionError when ``actual != expected``."""
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


def _expect_value_error(fn: object, arg: str) -> None:
    """Assert that calling ``fn(arg)`` raises ``ValueError``."""
    try:
        fn(arg)  # type: ignore[operator]
    except ValueError:
        return
    msg = f"expected ValueError for {arg!r}"
    raise AssertionError(msg)


class ParseShardSpecTests(unittest.TestCase):
    """Validation tests for ``parse_shard_spec``."""

    def test_valid_specs(self) -> None:
        """Valid 1-based <k>/<n> specs parse cleanly."""
        _expect_eq(shard_tests.parse_shard_spec("1/1"), (1, 1))
        _expect_eq(shard_tests.parse_shard_spec("1/4"), (1, 4))
        _expect_eq(shard_tests.parse_shard_spec("4/4"), (4, 4))
        _expect_eq(shard_tests.parse_shard_spec("2/12"), (2, 12))

    def test_invalid_specs(self) -> None:
        """Out-of-range or malformed shard specs raise ValueError."""
        bad_specs = [
            "",
            "0/4",
            "5/4",
            "1/0",
            "0/0",
            "-1/4",
            "1/-4",
            "1",
            "1/",
            "/4",
            "a/b",
            "1/2/3",
            " 1/4",
            "1/4 ",
            "01/4",
        ]
        for spec in bad_specs:
            _expect_value_error(shard_tests.parse_shard_spec, spec)


class PartitionShardTests(unittest.TestCase):
    """Partition completeness, disjointness, determinism, and balance tests."""

    def test_partition_complete_disjoint_and_balanced(self) -> None:
        """All shards form an exact balanced partition across Zig and C tests."""
        all_names = [f"mod_{i}_zig_tests" for i in range(15)] + [
            f"test_c_{i:03d}" for i in range(60)
        ]
        for total in (1, 2, 3, 4, 7):
            seen: list[str] = []
            zig_counts: list[int] = []
            total_counts: list[int] = []
            for idx in range(1, total + 1):
                indices, names = shard_tests.partition_shard(all_names, idx, total)
                _expect_eq(len(indices), len(names))
                _expect_eq(indices, sorted(indices))
                for pos in indices:
                    _expect(1 <= pos <= len(all_names), f"index out of bounds: {pos}")
                _expect_eq(sorted(all_names[pos - 1] for pos in indices), names)
                seen.extend(names)
                zig_counts.append(sum(1 for n in names if n.endswith("_zig_tests")))
                total_counts.append(len(names))
            _expect_eq(len(seen), len(all_names))
            _expect_eq(set(seen), set(all_names))
            _expect(
                max(zig_counts) - min(zig_counts) <= 1,
                f"unbalanced zig counts for total={total}: {zig_counts}",
            )
            _expect(
                max(total_counts) - min(total_counts) <= _MAX_TOTAL_SKEW,
                f"unbalanced total counts for total={total}: {total_counts}",
            )

    def test_partition_deterministic_under_registration_reordering(self) -> None:
        """Shard membership depends only on test names, not registration order."""
        forward = [f"z_{i}_zig_tests" for i in range(7)] + [f"test_u_{i}" for i in range(20)]
        reversed_names = list(reversed(forward))
        for idx in range(1, 5):
            _, names_fwd = shard_tests.partition_shard(forward, idx, 4)
            idx_rev, names_rev = shard_tests.partition_shard(reversed_names, idx, 4)
            _expect_eq(names_fwd, names_rev)
            _expect_eq(sorted(reversed_names[p - 1] for p in idx_rev), names_rev)

    def test_scoped_subset_with_empty_shard(self) -> None:
        """Scoped subset smaller than shard count yields empty trailing shards."""
        all_names = ["test_alpha", "test_beta", "test_gamma", "z_zig_tests"]
        selected = {"test_alpha", "test_beta"}
        seen: list[str] = []
        for idx in range(1, 5):
            indices, names = shard_tests.partition_shard(all_names, idx, 4, selected_names=selected)
            _expect_eq(len(indices), len(names))
            seen.extend(names)
        _expect_eq(set(seen), selected)
        empty_idx, empty_names = shard_tests.partition_shard(
            all_names, 4, 4, selected_names=selected
        )
        _expect_eq(empty_idx, [])
        _expect_eq(empty_names, [])


class RunTestsCliShardIntegrationTests(unittest.TestCase):
    """End-to-end CLI tests for ``tests/run_tests.sh`` sharding behavior."""

    def _bash_bin(self) -> str:
        """Return resolved bash executable path."""
        bash_bin = shutil.which("bash")
        if bash_bin is None:
            msg = "bash executable not found on PATH"
            raise RuntimeError(msg)
        return bash_bin

    def _make_stub_repo(self, root: Path, test_names: list[str]) -> tuple[Path, Path, Path, Path]:
        """Create a minimal worktree + stub ctest + mock build dir."""
        build_dir = root / "tests" / ("build-darwin" if sys.platform == "darwin" else "build-linux")
        build_dir.mkdir(parents=True, exist_ok=True)
        (root / "scripts/lib").mkdir(parents=True, exist_ok=True)
        (root / "scripts/lib/parallelism.sh").write_text(
            "ra8_max_jobs() { echo 2; }\n", encoding="utf-8"
        )
        for fname in ("run_tests.sh", "shard_tests.py"):
            src = TESTS_DIR / fname
            dst = root / "tests" / fname
            dst.write_text(src.read_text(encoding="utf-8"), encoding="utf-8")
            dst.chmod(dst.stat().st_mode | stat.S_IXUSR)

        all_json_path = root / "all_tests.json"
        all_json_path.write_text(
            json.dumps({"tests": [{"name": n} for n in test_names]}),
            encoding="utf-8",
        )
        invocations_log = root / "ctest_calls.log"
        bin_dir = root / "bin"
        bin_dir.mkdir()
        stub_ctest = bin_dir / "ctest"
        stub_ctest.write_text(
            f"""#!{sys.executable}
import json, re, sys
from pathlib import Path

args = sys.argv[1:]
all_tests = json.loads(Path({str(all_json_path)!r}).read_text())["tests"]
if "--show-only=json-v1" in args:
    regex = None
    if "-R" in args:
        regex = args[args.index("-R") + 1]
    out = [t for t in all_tests if regex is None or re.search(regex, t["name"])]
    print(json.dumps({{"tests": out}}))
    sys.exit(0)
with Path({str(invocations_log)!r}).open("a", encoding="utf-8") as fh:
    fh.write(json.dumps(args) + "\\n")
sys.exit(0)
""",
            encoding="utf-8",
        )
        stub_ctest.chmod(0o755)
        return root / "tests/run_tests.sh", bin_dir, invocations_log, all_json_path

    def test_cli_flag_and_env_override(self) -> None:
        """``--shard`` overrides ``RA8_TEST_SHARD`` and emits valid ``-I`` indices."""
        names = [f"m_{i}_zig_tests" for i in range(10)] + [f"test_x_{i:03d}" for i in range(700)]
        bash_bin = self._bash_bin()
        with tempfile.TemporaryDirectory() as tmp:
            run_sh, bin_dir, log_file, _ = self._make_stub_repo(Path(tmp), names)
            env = dict(os.environ)
            env["PATH"] = f"{bin_dir}{os.pathsep}{env.get('PATH', '')}"
            env["RA8_TEST_SHARD"] = "3/4"

            res_env = subprocess.run(  # noqa: S603
                [bash_bin, str(run_sh)],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            _expect_eq(res_env.returncode, 0)
            _expect("shard     : 3/4" in res_env.stdout, res_env.stdout)

            res_cli = subprocess.run(  # noqa: S603
                [bash_bin, str(run_sh), "--shard=1/4"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            _expect_eq(res_cli.returncode, 0)
            _expect("shard     : 1/4" in res_cli.stdout, res_cli.stdout)

            calls = [json.loads(line) for line in log_file.read_text().splitlines()]
            _expect_eq(len(calls), 2)
            for call in calls:
                _expect("-I" in call, f"missing -I in {call}")

    def test_floor_still_enforced_with_shard(self) -> None:
        """Sharding does not bypass MIN_TEST_COUNT floor on a shrunken build."""
        names = [f"test_only_{i}" for i in range(10)]
        bash_bin = self._bash_bin()
        with tempfile.TemporaryDirectory() as tmp:
            run_sh, bin_dir, log_file, _ = self._make_stub_repo(Path(tmp), names)
            env = dict(os.environ)
            env["PATH"] = f"{bin_dir}{os.pathsep}{env.get('PATH', '')}"
            res = subprocess.run(  # noqa: S603
                [bash_bin, str(run_sh), "--shard", "1/4"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            _expect(res.returncode != 0, "expected shrunken suite to fail floor check")
            _expect("floor is 691" in res.stderr, res.stderr)
            _expect(not log_file.exists(), "ctest should not run on shrunken suite")

    def test_invalid_shard_and_empty_scoped_shard(self) -> None:
        """Invalid shard exits 2; empty scoped shard exits 0 without running ctest."""
        names = [f"test_item_{i:03d}" for i in range(700)]
        bash_bin = self._bash_bin()
        with tempfile.TemporaryDirectory() as tmp:
            run_sh, bin_dir, log_file, _ = self._make_stub_repo(Path(tmp), names)
            env = dict(os.environ)
            env["PATH"] = f"{bin_dir}{os.pathsep}{env.get('PATH', '')}"

            bad = subprocess.run(  # noqa: S603
                [bash_bin, str(run_sh), "--shard", "5/4"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            _expect_eq(bad.returncode, 2)

            scoped = subprocess.run(  # noqa: S603
                [bash_bin, str(run_sh), "--shard", "1/4", "-R", "^test_item_69[89]$"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            _expect_eq(scoped.returncode, 0)
            _expect("shard     : 1/4 (1 of 2 tests)" in scoped.stdout, scoped.stdout)
            calls = [json.loads(line) for line in log_file.read_text().splitlines()]
            _expect_eq(calls[-1][calls[-1].index("-I") + 1], "0,0,0,1")
            log_file.unlink()

            empty = subprocess.run(  # noqa: S603
                [bash_bin, str(run_sh), "--shard", "4/4", "-R", "^test_item_000$"],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            _expect_eq(empty.returncode, 0)
            _expect("empty shard; nothing to run" in empty.stdout, empty.stdout)
            _expect(not log_file.exists(), "empty shard should not invoke ctest")


if __name__ == "__main__":
    unittest.main()
