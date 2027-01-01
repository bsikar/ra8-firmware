#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Verify intra-repo build.zig.zon pin parity across root, tools/eil_harness, and tests/eil."""

from __future__ import annotations

import pathlib
import re
import sys

DEP_RE = re.compile(
    r'\.(?P<name>[a-zA-Z0-9_]+)\s*=\s*\.\{'
    r'[^{}]*?\.url\s*=\s*"(?P<url>[^"]+)"'
    r'[^{}]*?\.hash\s*=\s*"(?P<hash>[^"]+)"',
    re.S,
)


def parse_deps(path: pathlib.Path) -> dict[str, tuple[str, str]]:
    text = path.read_text(encoding="utf-8")
    return {m.group("name"): (m.group("url"), m.group("hash")) for m in DEP_RE.finditer(text)}


def main() -> int:
    root = pathlib.Path(__file__).resolve().parents[2]
    zons = {
        "root": root / "build.zig.zon",
        "tools/eil_harness": root / "tools/eil_harness/build.zig.zon",
        "tests/eil": root / "tests/eil/build.zig.zon",
    }
    parsed = {label: parse_deps(path) for label, path in zons.items()}
    errors: list[str] = []

    for dep in ("fw_rpc", "ra8_target_model"):
        ref = parsed["root"].get(dep)
        if ref is None:
            errors.append(f"root build.zig.zon missing .{dep}")
            continue
        for label in ("tools/eil_harness", "tests/eil"):
            got = parsed[label].get(dep)
            if got != ref:
                errors.append(
                    f"diamond skew for .{dep}: {label} has {got}, root has {ref}"
                )

    emu_harness = parsed["tools/eil_harness"].get("ra8_emulator")
    emu_tests = parsed["tests/eil"].get("ra8_emulator")
    if emu_harness is None or emu_tests is None or emu_harness != emu_tests:
        errors.append(
            f"ra8_emulator pin mismatch: tools/eil_harness={emu_harness} vs tests/eil={emu_tests}"
        )

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        return 1
    print("check_zon_consistency: PASS (root, tools/eil_harness, tests/eil aligned)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
