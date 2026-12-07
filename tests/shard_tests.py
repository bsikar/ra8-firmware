#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Deterministic test-suite sharding helper for CTest invocations."""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

_SHARD_RE = re.compile(r"^([1-9][0-9]*)/([1-9][0-9]*)$")


def parse_shard_spec(spec: str) -> tuple[int, int]:
    """Parse and validate a ``<k>/<n>`` 1-based shard specification."""
    match = _SHARD_RE.fullmatch(spec)
    if match is None:
        msg = f"invalid shard spec {spec!r}: expected <k>/<n> with 1 <= k <= n"
        raise ValueError(msg)
    index = int(match.group(1))
    total = int(match.group(2))
    if index > total:
        msg = f"invalid shard spec {spec!r}: shard index {index} exceeds total {total}"
        raise ValueError(msg)
    return index, total


def extract_test_names(ctest_payload: dict[str, object]) -> list[str]:
    """Extract ordered test names from ``ctest --show-only=json-v1`` output."""
    raw_tests = ctest_payload.get("tests", [])
    if not isinstance(raw_tests, list):
        msg = "invalid ctest JSON: 'tests' must be a list"
        raise TypeError(msg)
    names: list[str] = []
    for entry in raw_tests:
        if not isinstance(entry, dict) or not isinstance(entry.get("name"), str):
            msg = "invalid ctest JSON: each test entry must have a string 'name'"
            raise TypeError(msg)
        names.append(entry["name"])
    return names


def partition_shard(
    all_names: list[str],
    shard_index: int,
    shard_total: int,
    selected_names: set[str] | None = None,
) -> tuple[list[int], list[str]]:
    """Deterministically select 1-based CTest indices and names for one shard.

    Serialized Zig suites (``*_zig_tests``) and all other suites are each
    sorted lexicographically and round-robined independently so every shard
    receives balanced serialized Zig work as well as balanced CTest counts.
    """
    if shard_index < 1 or shard_total < 1 or shard_index > shard_total:
        msg = f"invalid shard {shard_index}/{shard_total}"
        raise ValueError(msg)

    name_to_idx: dict[str, int] = {}
    for idx, name in enumerate(all_names, start=1):
        if name in name_to_idx:
            msg = f"duplicate CTest name in suite: {name!r}"
            raise ValueError(msg)
        name_to_idx[name] = idx

    candidates = [name for name in all_names if selected_names is None or name in selected_names]
    zig_names = sorted(name for name in candidates if name.endswith("_zig_tests"))
    other_names = sorted(name for name in candidates if not name.endswith("_zig_tests"))

    shard_names: list[str] = [
        name for pos, name in enumerate(zig_names) if (pos % shard_total) == (shard_index - 1)
    ]
    shard_names.extend(
        name for pos, name in enumerate(other_names) if (pos % shard_total) == (shard_index - 1)
    )

    shard_indices = sorted(name_to_idx[name] for name in shard_names)
    return shard_indices, sorted(shard_names)


def format_ctest_include_arg(indices: list[int]) -> str:
    """Format 1-based CTest indices as a ``ctest -I`` specification."""
    if not indices:
        return ""
    return "0,0,0," + ",".join(str(i) for i in indices)


def _load_json(path_str: str) -> dict[str, object]:
    """Load a JSON object from ``path_str`` (or stdin when ``-``)."""
    raw = sys.stdin.read() if path_str == "-" else Path(path_str).read_text(encoding="utf-8")
    payload = json.loads(raw)
    if not isinstance(payload, dict):
        msg = f"expected JSON object in {path_str}"
        raise TypeError(msg)
    return payload


def _parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    """Parse CLI arguments."""
    parser = argparse.ArgumentParser(
        description="Compute deterministic CTest shard indices from ctest --show-only=json-v1."
    )
    parser.add_argument("--shard", required=True, help="1-based shard spec <k>/<n>.")
    parser.add_argument(
        "--all-json",
        required=True,
        help="Path to full ctest --show-only=json-v1 output (or '-' for stdin).",
    )
    parser.add_argument(
        "--matched-json",
        default=None,
        help="Optional path to regex-filtered ctest --show-only=json-v1 output.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    """Compute shard selection and emit JSON metadata on stdout."""
    args = _parse_args(argv)
    try:
        shard_index, shard_total = parse_shard_spec(args.shard)
        all_names = extract_test_names(_load_json(args.all_json))
        selected_names: set[str] | None = None
        matched_count = len(all_names)
        if args.matched_json is not None:
            matched_list = extract_test_names(_load_json(args.matched_json))
            selected_names = set(matched_list)
            matched_count = len(matched_list)
        indices, shard_names = partition_shard(
            all_names, shard_index, shard_total, selected_names=selected_names
        )
    except (OSError, json.JSONDecodeError, ValueError, TypeError) as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2

    out = {
        "shard_index": shard_index,
        "shard_total": shard_total,
        "total_count": len(all_names),
        "matched_count": matched_count,
        "shard_count": len(indices),
        "ctest_i": format_ctest_include_arg(indices),
        "tests": shard_names,
    }
    print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())
