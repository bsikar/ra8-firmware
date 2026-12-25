# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit tests for scripts/emu/eil_parity.py (RFC 0002 Phase 1 promotion gate)."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import eil_parity

_REQUIRED_STREAK = 10
_EXPECTED_RATIO = 0.70
_RATIO_EPS = 1e-3


def _expect(cond: bool, msg: str) -> None:
    if not cond:
        raise AssertionError(msg)


def _expect_eq(actual: object, expected: object) -> None:
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


class EilParityTests(unittest.TestCase):
    """Tests for inline shadow parity comparison and 10-run streak tracking."""

    def _sample(self) -> tuple[dict[str, object], dict[str, object]]:
        bin_r: dict[str, object] = {
            "schema_version": 1,
            "engine": "eil_all",
            "wall_ms": 20000,
            "cases": [
                {
                    "app": "blink",
                    "verdict": "PASS",
                    "elf_sha256": "1" * 64,
                    "frame_sha256": "a" * 64,
                },
                {"app": "uart_smoke", "verdict": "PASS", "elf_sha256": "2" * 64},
                {"app": "neg_fault", "verdict": "FAIL", "elf_sha256": "3" * 64},
            ],
        }
        lib_r: dict[str, object] = {
            "schema_version": 1,
            "engine": "ra8_eil",
            "wall_ms": 14000,
            "counts": {"flakes": 0},
            "cases": [
                {
                    "app": "blink",
                    "verdict": "PASS",
                    "elf_sha256": "1" * 64,
                    "frame_sha256": "a" * 64,
                },
                {"app": "uart_smoke", "verdict": "PASS", "elf_sha256": "2" * 64},
                {"app": "neg_fault", "verdict": "FAIL", "elf_sha256": "3" * 64},
            ],
        }
        return bin_r, lib_r

    def test_clean_parity_and_speedup_pass(self) -> None:
        """Identical verdicts, hashes, zero flakes, and <=0.85x wall time pass."""
        bin_r, lib_r = self._sample()
        res = eil_parity.compare_reports(
            bin_r, lib_r, require_negative_fault=True, rerun_reports=[lib_r, lib_r]
        )
        _expect(bool(res["ok"]), "expected parity PASS")
        _expect(all(res["gates"].values()), "expected all gates true")
        _expect_eq(res["summary"]["matched_negative_faults"], 1)
        _expect(abs(res["summary"]["wall_ratio"] - _EXPECTED_RATIO) < _RATIO_EPS, "ratio mismatch")

    def test_missing_and_extra_inventory_fail(self) -> None:
        """Missing cases in lib-EIL fail inventory gate."""
        bin_r, lib_r = self._sample()
        lib_r["cases"] = list(lib_r["cases"])[:-1]  # type: ignore[arg-type]
        res = eil_parity.compare_reports(bin_r, lib_r)
        _expect(not res["ok"], "expected parity FAIL")
        _expect(not res["gates"]["inventory_ok"], "expected inventory_ok false")
        _expect_eq(res["diffs"]["missing_in_lib"], ["neg_fault"])

    def test_verdict_and_hash_mismatch_fail(self) -> None:
        """Diverging verdict, ELF SHA-256, or frame SHA-256 fail parity."""
        bin_r, lib_r = self._sample()
        cases = lib_r["cases"]
        cases[0]["verdict"] = "FAIL"  # type: ignore[index]
        cases[0]["elf_sha256"] = "9" * 64  # type: ignore[index]
        cases[0]["frame_sha256"] = "f" * 64  # type: ignore[index]
        res = eil_parity.compare_reports(bin_r, lib_r)
        _expect(not res["ok"], "expected parity FAIL")
        _expect(not res["gates"]["verdicts_ok"], "expected verdicts_ok false")
        _expect(not res["gates"]["hashes_ok"], "expected hashes_ok false")
        _expect_eq(len(res["diffs"]["elf_sha_diffs"]), 1)
        _expect_eq(len(res["diffs"]["frame_sha_diffs"]), 1)

    def test_wall_ratio_and_flake_fail(self) -> None:
        """Wall ratio > 0.85x and nonzero flake count fail parity."""
        bin_r, lib_r = self._sample()
        lib_r["wall_ms"] = 18000
        lib_r["counts"]["flakes"] = 1  # type: ignore[index]
        res = eil_parity.compare_reports(bin_r, lib_r)
        _expect(not res["ok"], "expected parity FAIL")
        _expect(not res["gates"]["wall_ratio_ok"], "expected wall_ratio_ok false")
        _expect(not res["gates"]["zero_flakes_ok"], "expected zero_flakes_ok false")

    def test_rerun_divergence_fails_zero_flake_gate(self) -> None:
        """Diverging 3/3 rerun verdict fails zero-flake gate."""
        bin_r, lib_r = self._sample()
        rerun_bad = json.loads(json.dumps(lib_r))
        rerun_bad["cases"][1]["verdict"] = "FAIL"
        res = eil_parity.compare_reports(bin_r, lib_r, rerun_reports=[lib_r, rerun_bad])
        _expect(not res["ok"], "expected parity FAIL")
        _expect(not res["gates"]["zero_flakes_ok"], "expected zero_flakes_ok false")
        _expect_eq(len(res["diffs"]["rerun_diffs"]), 1)

    def test_ten_consecutive_green_streak_tracker(self) -> None:
        """Ten consecutive green runs unlock promotion_ready and a failure resets it."""
        with tempfile.TemporaryDirectory() as td:
            hist = Path(td) / "streak.json"
            for i in range(_REQUIRED_STREAK - 1):
                st = eil_parity.update_streak(hist, run_id=f"r{i}", sha="a" * 40, parity_ok=True)
                _expect(not st["promotion_ready"], "should not be ready before 10")
            st10 = eil_parity.update_streak(hist, run_id="r9", sha="a" * 40, parity_ok=True)
            _expect(bool(st10["promotion_ready"]), "expected promotion_ready at 10")
            _expect_eq(st10["consecutive_green"], _REQUIRED_STREAK)
            st_reset = eil_parity.update_streak(hist, run_id="r10", sha="b" * 40, parity_ok=False)
            _expect(not st_reset["promotion_ready"], "failure must reset promotion_ready")
            _expect_eq(st_reset["consecutive_green"], 0)


if __name__ == "__main__":
    unittest.main()
