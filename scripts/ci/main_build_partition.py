#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Disjoint main-branch firmware build partition across EIL and build-cross.

Computes the exact non-overlapping build sets so ``eil-ek-ra8d2`` builds the
union of its curated smoke list and resolved ``ek-ra8d2`` HIL suite,
``eil-fpb-ra8e1`` and ``eil-fpb-ra4t1`` cover their respective HIL targets, and
``build-cross`` builds strictly the remaining matrix configurations.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import TypedDict

REPO_ROOT = Path(__file__).resolve().parents[2]
FPB_BOARDS: tuple[str, ...] = ("fpb-ra8e1", "fpb-ra4t1")

for _mod_dir in (
    str(REPO_ROOT / "scripts" / "ci"),
    str(REPO_ROOT / "scripts" / "dev"),
    str(REPO_ROOT / "ci"),
):
    if _mod_dir not in sys.path:
        sys.path.insert(0, _mod_dir)

import dep_graph  # noqa: E402
import ra8_apps  # noqa: E402
import validate_ci_config  # noqa: E402


class PartitionError(ValueError):
    """Raised when the main CI build partition violates a disjointness invariant."""

    @classmethod
    def invalid_matrix(cls) -> PartitionError:
        """Build error for an empty or duplicate canonical build matrix."""
        return cls("canonical build matrix is empty or contains duplicates")

    @classmethod
    def invalid_ci_config(cls) -> PartitionError:
        """Build error when resolved ci-config.json lacks a valid hil section."""
        return cls("resolved ci-config.json missing hil board mapping")

    @classmethod
    def empty_ek_smoke(cls) -> PartitionError:
        """Build error when the ek-ra8d2 smoke target list is empty."""
        return cls("ek-ra8d2 EIL smoke list is empty")

    @classmethod
    def empty_ek_hil(cls) -> PartitionError:
        """Build error when the ek-ra8d2 HIL suite resolved zero cases."""
        return cls("ek-ra8d2 HIL suite resolved zero cases")

    @classmethod
    def empty_fpb_smoke(cls, board: str) -> PartitionError:
        """Build error when an FPB board EIL smoke list is empty."""
        return cls(f"{board} EIL smoke list is empty")

    @classmethod
    def empty_fpb_hil(cls, board: str) -> PartitionError:
        """Build error when an FPB board HIL suite resolved zero cases."""
        return cls(f"{board} HIL suite resolved zero cases")

    @classmethod
    def empty_remainder(cls) -> PartitionError:
        """Build error when the non-EIL/HIL cross-build remainder is empty."""
        return cls("build-cross remainder is unexpectedly empty")

    @classmethod
    def missing_from_matrix(cls, scope: str, items: list[str]) -> PartitionError:
        """Build error when smoke entries do not belong to the canonical matrix."""
        return cls(f"{scope} smoke app(s) missing from build matrix: {items}")

    @classmethod
    def uncovered_fpb_hil(cls, board: str, items: list[str]) -> PartitionError:
        """Build error when an FPB HIL case is not covered by its smoke target."""
        return cls(f"{board} HIL case(s) not covered by smoke target: {items}")

    @classmethod
    def overlap(cls, left: str, right: str, items: list[str]) -> PartitionError:
        """Build error when two disjoint build sets intersect."""
        return cls(f"{left} overlaps {right}: {items}")

    @classmethod
    def incomplete_union(cls) -> PartitionError:
        """Build error when the partition union drops or adds matrix entries."""
        return cls("partition union does not equal full build matrix")

    @classmethod
    def unknown_smoke_selector(cls, selector: str) -> PartitionError:
        """Build error when a smoke.sh app name fails canonical resolution."""
        return cls(f"unknown or ambiguous EIL smoke app selector '{selector}'")

    @classmethod
    def missing_hil_app(cls, case_id: str) -> PartitionError:
        """Build error when a resolved HIL case is absent from app discovery."""
        return cls(f"HIL case '{case_id}' missing from discovered applications")

    @classmethod
    def duplicate_entries(cls, scope: str, items: list[str]) -> PartitionError:
        """Build error when a smoke or HIL input list contains duplicate IDs."""
        return cls(f"{scope} contains duplicate entries: {items}")


class PartitionCounts(TypedDict):
    """Exact cardinalities of the disjoint main-branch build subsets."""

    matrix: int
    ek_smoke: int
    ek_hil_total: int
    ek_hil_matrix: int
    ek_hil_extra: int
    overlap: int
    ek_union: int
    fpb: int
    remainder: int


class BuildPartition(TypedDict):
    """Disjoint canonical build lists and census summary."""

    ek_ra8d2_matrix: list[str]
    ek_ra8d2_extra: list[str]
    fpb_matrix: list[str]
    build_cross_remainder: list[str]
    counts: PartitionCounts


def _resolve_fpb_smoke_union(
    matrix_set: set[str],
    fpb_smoke_by_board: dict[str, list[str]],
    fpb_hil_by_board: dict[str, list[str]],
) -> set[str]:
    """Validate and merge FPB smoke targets that also feed FPB HIL."""
    fpb_set: set[str] = set()
    for board in FPB_BOARDS:
        board_smoke = set(fpb_smoke_by_board.get(board, ()))
        board_hil = set(fpb_hil_by_board.get(board, ()))
        if not board_smoke:
            raise PartitionError.empty_fpb_smoke(board)
        if not board_hil:
            raise PartitionError.empty_fpb_hil(board)
        uncovered = sorted(board_hil - board_smoke)
        if uncovered:
            raise PartitionError.uncovered_fpb_hil(board, uncovered)
        missing = sorted(board_smoke - matrix_set)
        if missing:
            raise PartitionError.missing_from_matrix(board, missing)
        fpb_set |= board_smoke
    return fpb_set


def _verify_disjoint_cover(
    matrix_set: set[str],
    ek_union_set: set[str],
    fpb_set: set[str],
    remainder_set: set[str],
) -> None:
    """Assert pairwise disjointness and exact cover over the canonical matrix."""
    for left_name, left_set, right_name, right_set in (
        ("ek-ra8d2 union", ek_union_set, "FPB set", fpb_set),
        ("ek-ra8d2 union", ek_union_set, "build-cross remainder", remainder_set),
        ("FPB set", fpb_set, "build-cross remainder", remainder_set),
    ):
        shared = sorted(left_set & right_set)
        if shared:
            raise PartitionError.overlap(left_name, right_name, shared)
    if (ek_union_set | fpb_set | remainder_set) != matrix_set:
        raise PartitionError.incomplete_union()
    if not remainder_set:
        raise PartitionError.empty_remainder()


def build_disjoint_partition(
    *,
    matrix_ids: list[str],
    ek_smoke_ids: list[str],
    ek_hil_all_ids: list[str],
    fpb_smoke_by_board: dict[str, list[str]],
    fpb_hil_by_board: dict[str, list[str]],
) -> BuildPartition:
    """Build and verify the disjoint partition from resolved canonical IDs."""
    matrix_set = set(matrix_ids)
    if len(matrix_set) != len(matrix_ids) or not matrix_set:
        raise PartitionError.invalid_matrix()

    ek_smoke_set = set(ek_smoke_ids)
    if not ek_smoke_set:
        raise PartitionError.empty_ek_smoke()
    if len(ek_smoke_set) != len(ek_smoke_ids):
        dups = sorted({x for x in ek_smoke_ids if ek_smoke_ids.count(x) > 1})
        scope = "ek-ra8d2 smoke"
        raise PartitionError.duplicate_entries(scope, dups)
    missing_ek_smoke = sorted(ek_smoke_set - matrix_set)
    if missing_ek_smoke:
        board_label = "ek-ra8d2"
        raise PartitionError.missing_from_matrix(board_label, missing_ek_smoke)

    ek_hil_set = set(ek_hil_all_ids)
    if not ek_hil_set:
        raise PartitionError.empty_ek_hil()
    if len(ek_hil_set) != len(ek_hil_all_ids):
        dups = sorted({x for x in ek_hil_all_ids if ek_hil_all_ids.count(x) > 1})
        scope = "ek-ra8d2 HIL"
        raise PartitionError.duplicate_entries(scope, dups)
    ek_hil_matrix_set = ek_hil_set & matrix_set
    ek_hil_extra = sorted(ek_hil_set - matrix_set)

    fpb_set = _resolve_fpb_smoke_union(matrix_set, fpb_smoke_by_board, fpb_hil_by_board)
    ek_union_set = ek_smoke_set | ek_hil_matrix_set
    remainder_set = matrix_set - ek_union_set - fpb_set
    _verify_disjoint_cover(matrix_set, ek_union_set, fpb_set, remainder_set)

    return {
        "ek_ra8d2_matrix": sorted(ek_union_set),
        "ek_ra8d2_extra": ek_hil_extra,
        "fpb_matrix": sorted(fpb_set),
        "build_cross_remainder": sorted(remainder_set),
        "counts": {
            "matrix": len(matrix_set),
            "ek_smoke": len(ek_smoke_set),
            "ek_hil_total": len(ek_hil_set),
            "ek_hil_matrix": len(ek_hil_matrix_set),
            "ek_hil_extra": len(ek_hil_extra),
            "overlap": len(ek_smoke_set & ek_hil_matrix_set),
            "ek_union": len(ek_union_set),
            "fpb": len(fpb_set),
            "remainder": len(remainder_set),
        },
    }


def compute_partition(repo_root: Path = REPO_ROOT) -> BuildPartition:
    """Resolve and verify the live repository's disjoint main build partition."""
    all_apps = ra8_apps._get_all_apps()  # noqa: SLF001
    rel_dir_to_id = {Path(app["rel_dir"]).as_posix(): ra8_apps.app_id(app) for app in all_apps}

    def resolve_smoke_name(name: str) -> str:
        app = ra8_apps.find_app(name)
        if app is None:
            raise PartitionError.unknown_smoke_selector(name)
        return ra8_apps.app_id(app)

    def resolve_hil_case_id(case_id: str) -> str:
        if case_id not in rel_dir_to_id:
            raise PartitionError.missing_hil_app(case_id)
        return rel_dir_to_id[case_id]

    matrix_ids = [cfg["id"] for cfg in ra8_apps.get_build_configs()]
    smoke_map = dep_graph._parse_smoke_apps(repo_root)  # noqa: SLF001
    ci_resolved = validate_ci_config.validate_ci_config(
        repo_root / "ci" / "ci-config.json", repo_root
    )
    hil_resolved = ci_resolved["hil"]
    if not isinstance(hil_resolved, dict):
        raise PartitionError.invalid_ci_config()

    ek_cases = hil_resolved["ek-ra8d2"]["cases"]
    ek_smoke_ids = [resolve_smoke_name(name) for name in smoke_map["ek-ra8d2"]]
    ek_hil_all_ids = [resolve_hil_case_id(str(c["id"])) for c in ek_cases]

    fpb_smoke_by_board = {
        board: [resolve_smoke_name(name) for name in smoke_map[board]] for board in FPB_BOARDS
    }
    fpb_hil_by_board = {
        board: [resolve_hil_case_id(str(c["id"])) for c in hil_resolved[board]["cases"]]
        for board in FPB_BOARDS
    }

    return build_disjoint_partition(
        matrix_ids=matrix_ids,
        ek_smoke_ids=ek_smoke_ids,
        ek_hil_all_ids=ek_hil_all_ids,
        fpb_smoke_by_board=fpb_smoke_by_board,
        fpb_hil_by_board=fpb_hil_by_board,
    )


def main(argv: list[str] | None = None) -> int:
    """CLI entrypoint for inspecting or streaming main CI build sets."""
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument(
        "--set",
        choices=("ek-ra8d2-matrix", "ek-ra8d2-extra", "fpb-matrix", "build-cross-remainder"),
        help="emit the selected canonical build ID list",
    )
    mode.add_argument(
        "--summary",
        action="store_true",
        help="print partition counts and non-matrix extras as JSON",
    )
    parser.add_argument(
        "--nul",
        action="store_true",
        help="NUL-delimit emitted --set items (for all_examples.sh --selected0)",
    )
    args = parser.parse_args(argv)

    partition = compute_partition(REPO_ROOT)
    if args.summary:
        print(
            json.dumps(
                {
                    "counts": partition["counts"],
                    "ek_ra8d2_extra": partition["ek_ra8d2_extra"],
                },
                indent=2,
            )
        )
        return 0

    set_key_map: dict[str, tuple[str, ...]] = {
        "ek-ra8d2-matrix": tuple(partition["ek_ra8d2_matrix"]),
        "ek-ra8d2-extra": tuple(partition["ek_ra8d2_extra"]),
        "fpb-matrix": tuple(partition["fpb_matrix"]),
        "build-cross-remainder": tuple(partition["build_cross_remainder"]),
    }
    sep = "\0" if args.nul else "\n"
    for item in set_key_map[args.set]:
        sys.stdout.write(f"{item}{sep}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
