#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Unit and repository-integration tests for scripts/ci/main_build_partition.py."""

from __future__ import annotations

import contextlib
import io
import json
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import main_build_partition as mbp

REPO_ROOT = Path(__file__).resolve().parents[2]
MIN_EK_UNION_SIZE = 100
MIN_REMAINDER_SIZE = 50


def _expect(condition: bool, message: str) -> None:
    if not condition:
        raise AssertionError(message)


def _expect_eq(actual: object, expected: object) -> None:
    if actual != expected:
        msg = f"expected {expected!r}, got {actual!r}"
        raise AssertionError(msg)


class MainBuildPartitionTests(unittest.TestCase):
    """Verify exact disjoint partition invariants on live repo and synthetic cases."""

    def test_live_repository_partition(self) -> None:
        """Check live repository counts, disjointness, and non-matrix extras."""
        part = mbp.compute_partition(REPO_ROOT)
        ek_mat = set(part["ek_ra8d2_matrix"])
        ek_extra = set(part["ek_ra8d2_extra"])
        fpb_mat = set(part["fpb_matrix"])
        remainder = set(part["build_cross_remainder"])
        counts = part["counts"]

        _expect(len(ek_mat) > MIN_EK_UNION_SIZE, f"unexpectedly small ek_mat: {len(ek_mat)}")
        _expect(len(fpb_mat) > 0, "fpb_mat must be non-empty")
        _expect(
            len(remainder) > MIN_REMAINDER_SIZE, f"unexpectedly small remainder: {len(remainder)}"
        )
        _expect(not (ek_mat & fpb_mat), "ek_mat overlaps fpb_mat")
        _expect(not (ek_mat & remainder), "ek_mat overlaps remainder")
        _expect(not (fpb_mat & remainder), "fpb_mat overlaps remainder")
        _expect_eq(
            counts["ek_union"] + counts["fpb"] + counts["remainder"],
            counts["matrix"],
        )
        _expect(
            "ek_ra8d2::hw_validated::hil::ra8_box_pair_zig" in ek_mat,
            "ra8_box_pair_zig must be in ek_ra8d2_matrix",
        )
        _expect(
            "ek_ra8d2::hw_validated::hil::ra8_box_pair_zig" not in remainder,
            "ra8_box_pair_zig must not be in remainder",
        )
        _expect(not ek_extra, f"unexpected ek_ra8d2_extra entries: {ek_extra}")

    def test_cli_summary_and_nul_streams(self) -> None:
        """Verify --summary JSON output and --set NUL stream parity via CLI main()."""
        summary_buf = io.StringIO()
        with contextlib.redirect_stdout(summary_buf):
            rc_sum = mbp.main(["--summary"])
        _expect_eq(rc_sum, 0)
        summary = json.loads(summary_buf.getvalue())
        c = summary["counts"]
        _expect_eq(c["ek_union"] + c["fpb"] + c["remainder"], c["matrix"])

        rem_buf = io.StringIO()
        with contextlib.redirect_stdout(rem_buf):
            rc_rem = mbp.main(["--set", "build-cross-remainder", "--nul"])
        _expect_eq(rc_rem, 0)
        rem_items = [item for item in rem_buf.getvalue().split("\0") if item]
        _expect_eq(len(rem_items), c["remainder"])

    def test_synthetic_rejects_uncovered_fpb_hil_case(self) -> None:
        """Fail closed when an FPB HIL case is not covered by its smoke target."""
        raised = False
        try:
            mbp.build_disjoint_partition(
                matrix_ids=["a", "b", "c", "fpb_a", "fpb_b"],
                ek_smoke_ids=["a"],
                ek_hil_all_ids=["b"],
                fpb_smoke_by_board={"fpb-ra8e1": ["fpb_a"], "fpb-ra4t1": ["fpb_b"]},
                fpb_hil_by_board={
                    "fpb-ra8e1": ["fpb_a", "fpb_new"],
                    "fpb-ra4t1": ["fpb_b"],
                },
            )
        except mbp.PartitionError as exc:
            raised = "fpb-ra8e1 HIL case(s) not covered" in str(exc)
        _expect(raised, "expected PartitionError for uncovered fpb-ra8e1 HIL case")

    def test_synthetic_handles_non_matrix_extra_hil_app(self) -> None:
        """Keep non-matrix HIL apps in ek_ra8d2_extra and disjoint from remainder."""
        part = mbp.build_disjoint_partition(
            matrix_ids=["ek1", "ek2", "rem1", "fpb1", "fpb2"],
            ek_smoke_ids=["ek1"],
            ek_hil_all_ids=["ek1", "ek2", "rust_hil"],
            fpb_smoke_by_board={"fpb-ra8e1": ["fpb1"], "fpb-ra4t1": ["fpb2"]},
            fpb_hil_by_board={"fpb-ra8e1": ["fpb1"], "fpb-ra4t1": ["fpb2"]},
        )
        _expect_eq(part["ek_ra8d2_matrix"], ["ek1", "ek2"])
        _expect_eq(part["ek_ra8d2_extra"], ["rust_hil"])
        _expect_eq(part["build_cross_remainder"], ["rem1"])

    def test_synthetic_rejects_duplicate_and_overlapping_inputs(self) -> None:
        """Fail closed on duplicate matrix/smoke/HIL IDs and EK/FPB overlap."""
        cases = (
            (
                "duplicate matrix ID",
                ["ek1", "ek1", "rem1", "fpb1", "fpb2"],
                ["ek1"],
                ["ek1"],
            ),
            (
                "duplicate ek smoke ID",
                ["ek1", "rem1", "fpb1", "fpb2"],
                ["ek1", "ek1"],
                ["ek1"],
            ),
            (
                "EK/FPB overlap",
                ["ek1", "rem1", "fpb1", "fpb2"],
                ["ek1", "fpb1"],
                ["ek1"],
            ),
        )
        for label, matrix_ids, ek_smoke_ids, ek_hil_all_ids in cases:
            raised = False
            try:
                mbp.build_disjoint_partition(
                    matrix_ids=matrix_ids,
                    ek_smoke_ids=ek_smoke_ids,
                    ek_hil_all_ids=ek_hil_all_ids,
                    fpb_smoke_by_board={"fpb-ra8e1": ["fpb1"], "fpb-ra4t1": ["fpb2"]},
                    fpb_hil_by_board={"fpb-ra8e1": ["fpb1"], "fpb-ra4t1": ["fpb2"]},
                )
            except mbp.PartitionError:
                raised = True
            _expect(raised, f"expected PartitionError for {label}")


if __name__ == "__main__":
    unittest.main()
