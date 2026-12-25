#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Multi-arch portability audit and CI gate (RA8FW-1827).

Audits hardware-neutral firmware packages (``libs/fw_*``), neutral interface
layers (``libs/core/if``, ``libs/core/if_stub``), and non-Renesas reference boards
(``libs/board_*``) for hidden Renesas/RA8 dependencies, C interop leaks, and
hardcoded RA8 silicon/board constants.

What this gate enforces
-----------------------
1. **No Renesas/RA8 package dependencies** in ``build.zig.zon`` or
   ``build.zig`` of portable libraries or non-Renesas boards (excluding the
   shared host-target build helper ``ra8_zig_build``).
2. **No Renesas/RA8 module imports** (``@import("ra8_*")``,
   ``@import("if_ra8_*")``, ``@import("*fsp*")``, ``@import("*renesas*")``) in
   portable Zig source files.
3. **Zero C interop** (``@import("c")``, ``@cImport``) in portable libraries
   and non-Renesas boards, plus zero ``.c``/``.h``/``*_abi.zig``/``*_shim.zig``
   files in ``libs/board_*``.
4. **No new hardcoded RA8 silicon/board constants** (e.g. ``ek_ra8d2_*``,
   ``ra8p1_base_addr``, RA8D2 IPC ``0x4002_0000``, RA8P1 NPU ``0x4014_0000``,
   EK-RA8D2 shared SRAM ``0x2210_0000``, or FSP register symbols) in
   production ``src/`` code of ``libs/fw_*`` and ``libs/core/if``.

Shrinking baseline
------------------
Pre-existing Renesas/RA8 couplings discovered during the RA8FW-1827 audit in
untouched ``libs/fw_*`` files are recorded explicitly in
``KNOWN_BASELINE_FINDINGS`` so this gate passes today while:

* Failing immediately on any **new** portability regression.
* Failing on any **stale** baseline entry once fixed (strictly shrinking).
* Reporting the full honest audit table with ``--audit`` (or failing on any
  non-zero baseline with ``--strict``).

Usage::

    python3 scripts/checks/check_portability_gate.py
    python3 scripts/checks/check_portability_gate.py --audit
    python3 scripts/checks/check_portability_gate.py --strict
    python3 scripts/checks/check_portability_gate.py --json
    python3 scripts/checks/check_portability_gate.py --selftest
"""

from __future__ import annotations

import argparse
import json
import re
import sys
import tempfile
from dataclasses import asdict, dataclass
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from lint_targets import REPO_ROOT

_ZIG_TEST_START_RE = re.compile(
    r'^test(?:\s+"(?:[^"\\]|\\.)*"|\s+[A-Za-z_][A-Za-z0-9_]*)?\s*\{(.*)$'
)

_IMPORT_RE = re.compile(r'@import\(\s*"([^"]+)"\s*\)')
_CIMPORT_RE = re.compile(r"@cImport\b")
_ZON_PATH_RE = re.compile(
    r'\.(?P<name>[A-Za-z0-9_@" -]+?)\s*=\s*\.\{\s*\.path\s*=\s*"(?P<path>[^"]+)"'
)
_BUILD_DEP_RE = re.compile(
    r'b\.(?:dependency|lazyDependency)\(\s*"(?P<name>[^"]+)"'
)

# Forbidden non-local module/dependency substrings for portable packages.
_FORBIDDEN_DEP_TOKENS: tuple[str, ...] = (
    "ra8_",
    "if_ra8_",
    "renesas",
    "fsp",
    "fw_arch_armv8m",
    "ek_ra",
    "fpb_ra",
)

# Hardcoded Renesas/RA8 silicon constants or FSP hardware identifiers.
_RA8_SILICON_RE = re.compile(
    r"(?:"
    r"\b(?:R_IOPORT|R_SCI|R_SPI|R_IIC|R_GPT|R_CGC|R_ICU|R_FSP|FSP_|R7FA)[A-Za-z0-9_]*"
    r"|\b(?:ek_ra8d2|ekRa8d2|fpb_ra8e1|fpb_ra4t1|ra8p1_base_addr)[A-Za-z0-9_]*"
    r"|0x4002_0000\b"
    r"|0x5002_0000\b"
    r"|0x4014_0000\b"
    r"|0x2210_0000\b"
    r"|0x221A_0000\b"
    r")"
)

# Pre-existing RA8 couplings found by the honest RA8FW-1827 audit in untouched
# `libs/fw_*` files. Keyed by `(rel_path, rule, token)` so line-number shifts
# do not churn the baseline while any new file/rule/token fails immediately.
KNOWN_BASELINE_FINDINGS: dict[tuple[str, str, str], str] = {
    (
        "libs/codecs/fw_webp/build.zig.zon",
        "zon-ra8-dep",
        "fw_arch_armv8m -> ../../core/fw_arch_armv8m",
    ): "fw_webp promoted from apps/shared_libs/ in R1 links fw_arch_armv8m for Helium/host bench",
    (
        "libs/codecs/fw_webp/build.zig",
        "build-ra8-dep",
        "fw_arch_armv8m",
    ): "fw_webp promoted from apps/shared_libs/ in R1 links fw_arch_armv8m in build graph",
    (
        "libs/core/fw_core/build.zig.zon",
        "zon-ra8-dep",
        "fw_arch_armv8m -> ../fw_arch_armv8m",
    ): "fw_core crashlog imports Armv8-M fault_record layout from libs/core/fw_arch_armv8m",
    (
        "libs/core/fw_core/build.zig",
        "build-ra8-dep",
        "fw_arch_armv8m",
    ): "fw_core build wires fw_arch_armv8m fault_record module into crashlog",
    (
        "libs/core/fw_npu/src/mmio.zig",
        "ra8-silicon-const",
        "ra8p1_base_addr",
    ): "fw_npu default Ethos-U55 MMIO base hardcodes RA8P1 address",
    (
        "libs/core/fw_npu/src/mmio.zig",
        "ra8-silicon-const",
        "0x4014_0000",
    ): "fw_npu default Ethos-U55 MMIO base address (RA8P1)",
    (
        "libs/os/fw_rtos/src/mpu.zig",
        "ra8-silicon-const",
        "ek_ra8d2_shared_sram_base",
    ): "fw_rtos MPU defines EK-RA8D2 shared SRAM reserved window constant",
    (
        "libs/os/fw_rtos/src/mpu.zig",
        "ra8-silicon-const",
        "0x2210_0000",
    ): "fw_rtos MPU hardcodes EK-RA8D2 shared SRAM start address",
    (
        "libs/os/fw_rtos/src/mpu.zig",
        "ra8-silicon-const",
        "ek_ra8d2_shared_sram_end",
    ): "fw_rtos MPU defines EK-RA8D2 shared SRAM end constant",
    (
        "libs/os/fw_rtos/src/mpu.zig",
        "ra8-silicon-const",
        "0x221A_0000",
    ): "fw_rtos MPU hardcodes EK-RA8D2 shared SRAM end address",
    (
        "libs/os/fw_rtos/src/grant.zig",
        "ra8-silicon-const",
        "ek_ra8d2_shared_sram_base",
    ): "fw_rtos grant validator references EK-RA8D2 shared SRAM base",
    (
        "libs/os/fw_rtos/src/grant.zig",
        "ra8-silicon-const",
        "ek_ra8d2_shared_sram_end",
    ): "fw_rtos grant validator references EK-RA8D2 shared SRAM end",
    (
        "libs/os/fw_rtos/src/module_loader.zig",
        "ra8-silicon-const",
        "ek_ra8d2_shared_sram_base",
    ): "fw_rtos module loader references EK-RA8D2 shared SRAM base",
    (
        "libs/os/fw_rtos/src/module_loader.zig",
        "ra8-silicon-const",
        "ek_ra8d2_shared_sram_end",
    ): "fw_rtos module loader references EK-RA8D2 shared SRAM end",
    (
        "libs/os/fw_rtos/src/tz.zig",
        "ra8-silicon-const",
        "ekRa8d2Canonical",
    ): "fw_rtos TrustZone boundary preset embeds EK-RA8D2 memory map",
    (
        "libs/os/fw_rtos/src/perf_harness.zig",
        "ra8-silicon-const",
        "ek_ra8d2_silicon_hil_pending",
    ): "fw_rtos perf harness enum names EK-RA8D2 HIL provenance",
    (
        "libs/os/fw_rtos/src/perf_harness.zig",
        "ra8-silicon-const",
        "ekRa8d2Canonical",
    ): "fw_rtos perf harness uses EK-RA8D2 canonical TZ boundary preset",
}


@dataclass(frozen=True)
class Finding:
    path: str
    line: int
    rule: str
    token: str
    detail: str
    baselined: bool = False

    def key(self) -> tuple[str, str, str]:
        return (self.path, self.rule, self.token)


def _strip_line_comment(line: str) -> str:
    """Return code before `//` outside string literals (lightweight scan)."""
    in_str = False
    escaped = False
    i = 0
    n = len(line)
    while i < n:
        ch = line[i]
        if in_str:
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                in_str = False
        else:
            if ch == '"':
                in_str = True
            elif ch == "/" and i + 1 < n and line[i + 1] == "/":
                return line[:i]
        i += 1
    return line


def _is_forbidden_dep(name: str, path: str = "") -> bool:
    clean_name = name.strip().strip('@"').lower()
    if clean_name == "ra8_zig_build":
        return False
    combined = f"{clean_name} {path.lower()}"
    return any(tok in combined for tok in _FORBIDDEN_DEP_TOKENS)


def _production_lines(text: str) -> list[tuple[int, str]]:
    """Return (1-based line_no, text) strictly above the first col-0 `test` block."""
    out: list[tuple[int, str]] = []
    for idx, line in enumerate(text.splitlines(), 1):
        if _ZIG_TEST_START_RE.match(line.rstrip("\r")) is not None:
            break
        out.append((idx, line))
    return out

DOMAIN_DIRS: tuple[str, ...] = (
    "core",
    "os",
    "drivers",
    "boards",
    "hal",
    "codecs",
    "net",
    "security",
)


def discover_portable_packages(repo_root: Path) -> tuple[list[Path], list[Path]]:
    """Return `(portable_libs, non_renesas_boards)` under `libs/` (8-domain or flat)."""
    libs_dir = repo_root / "libs"
    if not libs_dir.is_dir():
        return ([], [])
    candidates: list[Path] = []
    for entry in sorted(libs_dir.iterdir()):
        if not entry.is_dir():
            continue
        if entry.name in DOMAIN_DIRS and not (entry / "build.zig").exists():
            candidates.extend(sorted(sub for sub in entry.iterdir() if sub.is_dir()))
        else:
            candidates.append(entry)
    portable: list[Path] = []
    boards: list[Path] = []
    for entry in candidates:
        name = entry.name
        if name.startswith(("fw_board_", "board_")):
            boards.append(entry)
        elif name.startswith("fw_") or name in ("if", "if_stub"):
            portable.append(entry)
    return (portable, boards)


def scan_package(
    pkg_dir: Path,
    repo_root: Path,
    *,
    is_non_renesas_board: bool,
    baseline: dict[tuple[str, str, str], str],
) -> list[Finding]:
    findings: list[Finding] = []

    def add(rel: str, line: int, rule: str, token: str, detail: str) -> None:
        key = (rel, rule, token)
        findings.append(
            Finding(
                path=rel,
                line=line,
                rule=rule,
                token=token,
                detail=detail,
                baselined=(key in baseline),
            )
        )

    # 1. Check build.zig.zon dependencies.
    zon_path = pkg_dir / "build.zig.zon"
    if zon_path.is_file():
        rel = zon_path.relative_to(repo_root).as_posix()
        text = zon_path.read_text(encoding="utf-8", errors="replace")
        for lineno, line in enumerate(text.splitlines(), 1):
            code = _strip_line_comment(line)
            for m in _ZON_PATH_RE.finditer(code):
                dep_name = m.group("name").strip().strip('@"')
                dep_path = m.group("path")
                if _is_forbidden_dep(dep_name, dep_path):
                    token = f"{dep_name} -> {dep_path}"
                    add(
                        rel,
                        lineno,
                        "zon-ra8-dep",
                        token,
                        f"forbidden Renesas/arch dependency in build.zig.zon: {token}",
                    )

    # 2. Check build.zig b.dependency() calls.
    build_zig = pkg_dir / "build.zig"
    if build_zig.is_file():
        rel = build_zig.relative_to(repo_root).as_posix()
        text = build_zig.read_text(encoding="utf-8", errors="replace")
        for lineno, line in enumerate(text.splitlines(), 1):
            code = _strip_line_comment(line)
            for m in _BUILD_DEP_RE.finditer(code):
                dep_name = m.group("name")
                if _is_forbidden_dep(dep_name):
                    add(
                        rel,
                        lineno,
                        "build-ra8-dep",
                        dep_name,
                        f"forbidden Renesas/arch build dependency: {dep_name}",
                    )

    # 3. Walk files in package (skip zig-out / .zig-cache build outputs).
    for f in sorted(pkg_dir.rglob("*")):
        if not f.is_file():
            continue
        rel_parts = f.relative_to(pkg_dir).parts
        if any(p in (".zig-cache", "zig-out", "build") for p in rel_parts):
            continue
        rel = f.relative_to(repo_root).as_posix()

        # Non-Renesas board packages must maintain pure-Zig invariants.
        if is_non_renesas_board:
            if f.suffix in (".c", ".h", ".cc", ".cpp"):
                add(
                    rel,
                    1,
                    "board-non-zig",
                    f.name,
                    f"non-Zig C/C++ source forbidden in {pkg_dir.name}: {f.name}",
                )
            if f.name.endswith("_abi.zig") or f.name.endswith("_shim.zig"):
                add(
                    rel,
                    1,
                    "board-abi-shim",
                    f.name,
                    f"legacy *_abi.zig/*_shim.zig wrapper forbidden in {pkg_dir.name}",
                )

        if f.suffix != ".zig":
            continue

        text = f.read_text(encoding="utf-8", errors="replace")
        in_src = len(rel_parts) >= 1 and rel_parts[0] == "src"
        is_build_file = f.name == "build.zig"

        for lineno, line in _production_lines(text):
            code = _strip_line_comment(line)
            if not code.strip():
                continue

            # C interop check everywhere in production code.
            if _CIMPORT_RE.search(code):
                add(rel, lineno, "c-interop", "@cImport", "forbidden @cImport in portable Zig")

            for m in _IMPORT_RE.finditer(code):
                target = m.group(1)
                if target == "c":
                    add(rel, lineno, "c-interop", '@import("c")', 'forbidden @import("c")')
                    continue
                if target in ("std", "builtin", "root", "build_options"):
                    continue
                if is_build_file and target == "ra8_zig_build":
                    continue
                # Same-package local .zig imports (e.g. `ra8_fs_alloc.zig` inside `fw_fs`)
                # are local files, not cross-package Renesas imports.
                if target.endswith(".zig") and not target.startswith(".."):
                    continue
                if _is_forbidden_dep(target):
                    add(
                        rel,
                        lineno,
                        "zig-ra8-import",
                        target,
                        f'forbidden Renesas/arch @import("{target}")',
                    )

            # Hardcoded RA8 silicon / board constants in production `src/`.
            if in_src and not is_non_renesas_board:
                for m in _RA8_SILICON_RE.finditer(code):
                    tok = m.group(0)
                    add(
                        rel,
                        lineno,
                        "ra8-silicon-const",
                        tok,
                        f"hardcoded Renesas/RA8 silicon or board constant: {tok}",
                    )

    return findings


def run_audit(
    repo_root: Path,
    baseline: dict[tuple[str, str, str], str] | None = None,
) -> dict[str, object]:
    active_baseline = KNOWN_BASELINE_FINDINGS if baseline is None else baseline
    portable, boards = discover_portable_packages(repo_root)
    all_findings: list[Finding] = []
    for pkg in portable:
        all_findings.extend(
            scan_package(pkg, repo_root, is_non_renesas_board=False, baseline=active_baseline)
        )
    for pkg in boards:
        all_findings.extend(
            scan_package(pkg, repo_root, is_non_renesas_board=True, baseline=active_baseline)
        )

    # Deduplicate baseline key tracking while preserving every finding instance.
    seen_keys = {f.key() for f in all_findings}
    stale_baseline = sorted(k for k in active_baseline if k not in seen_keys)
    new_findings = [f for f in all_findings if not f.baselined]
    baselined_findings = [f for f in all_findings if f.baselined]

    return {
        "portable_packages": [p.name for p in portable],
        "non_renesas_boards": [p.name for p in boards],
        "new_findings": new_findings,
        "baselined_findings": baselined_findings,
        "stale_baseline": stale_baseline,
    }


def _run_selftest() -> int:
    with tempfile.TemporaryDirectory(prefix="portability-gate-selftest-") as td:
        root = Path(td)
        # 1. Clean portable lib + clean non-Renesas board -> pass.
        (root / "libs" / "fw_demo" / "src").mkdir(parents=True)
        (root / "libs" / "fw_demo" / "build.zig.zon").write_text(
            '.{ .name = .fw_demo, .dependencies = .{ .ra8_zig_build = .{ .path = "../../tools/host_ar" } } }\n',
            encoding="utf-8",
        )
        (root / "libs" / "fw_demo" / "src" / "root.zig").write_text(
            'const std = @import("std");\npub fn add(a: u32, b: u32) u32 { return a + b; }\n'
            'test "ok" { const x = 0x4002_0000; _ = x; }\n',
            encoding="utf-8",
        )
        (root / "libs" / "board_test" / "src").mkdir(parents=True)
        (root / "libs" / "board_test" / "src" / "root.zig").write_text(
            'const fw_if = @import("fw_if");\npub const ok = true;\n',
            encoding="utf-8",
        )

        clean = run_audit(root, baseline={})
        assert not clean["new_findings"], f"expected clean fixture, got {clean['new_findings']}"
        assert not clean["stale_baseline"]

        # 2. Inject violations: zon dep, zig import, c interop, silicon const, board .c file.
        (root / "libs" / "fw_bad" / "src").mkdir(parents=True)
        (root / "libs" / "fw_bad" / "build.zig.zon").write_text(
            '.{ .name = .fw_bad, .dependencies = .{ .ra8_hal = .{ .path = "../ra8_hal" } } }\n',
            encoding="utf-8",
        )
        (root / "libs" / "fw_bad" / "src" / "bad.zig").write_text(
            'const hal = @import("ra8_hal");\n'
            'const c = @import("c");\n'
            "pub const base: usize = 0x4014_0000;\n",
            encoding="utf-8",
        )
        (root / "libs" / "board_test" / "src" / "legacy_shim.zig").write_text(
            "pub const x = 1;\n", encoding="utf-8"
        )
        (root / "libs" / "board_test" / "src" / "bad.c").write_text(
            "int x = 0;\n", encoding="utf-8"
        )

        dirty = run_audit(root, baseline={})
        rules = {f.rule for f in dirty["new_findings"]}  # type: ignore[union-attr]
        expected_rules = {
            "zon-ra8-dep",
            "zig-ra8-import",
            "c-interop",
            "ra8-silicon-const",
            "board-abi-shim",
            "board-non-zig",
        }
        missing = expected_rules - rules
        assert not missing, f"selftest missed rules: {missing} (got {rules})"

        # 3. Stale baseline check must fire when a baselined finding no longer exists.
        stale = run_audit(
            root,
            baseline={("libs/fw_demo/src/root.zig", "ra8-silicon-const", "0x4014_0000"): "stale"},
        )
        assert stale["stale_baseline"], "selftest expected stale baseline detection"

    print("check_portability_gate.py: selftest PASS (all 6 violation rules + stale baseline)")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Audit and enforce non-Renesas portability for libs/fw_*, libs/if*, libs/board_*."
    )
    parser.add_argument("--repo-root", type=Path, default=REPO_ROOT)
    parser.add_argument(
        "--audit",
        action="store_true",
        help="Print full audit breakdown including known pre-existing baseline findings.",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="Fail even on baselined pre-existing RA8 couplings.",
    )
    parser.add_argument("--json", action="store_true", help="Emit JSON report.")
    parser.add_argument("--selftest", action="store_true", help="Run built-in self-test.")
    args = parser.parse_args(argv)

    if args.selftest:
        return _run_selftest()

    result = run_audit(args.repo_root.resolve())
    new_findings: list[Finding] = result["new_findings"]  # type: ignore[assignment]
    baselined: list[Finding] = result["baselined_findings"]  # type: ignore[assignment]
    stale: list[tuple[str, str, str]] = result["stale_baseline"]  # type: ignore[assignment]
    portable: list[str] = result["portable_packages"]  # type: ignore[assignment]
    boards: list[str] = result["non_renesas_boards"]  # type: ignore[assignment]

    if args.json:
        payload = {
            "portable_packages_count": len(portable),
            "non_renesas_boards": boards,
            "new_findings": [asdict(f) for f in new_findings],
            "baselined_findings": [asdict(f) for f in baselined],
            "stale_baseline": [list(k) for k in stale],
        }
        print(json.dumps(payload, indent=2))
    else:
        print(
            f"check_portability_gate.py: scanned {len(portable)} portable libs "
            f"(libs/fw_*, libs/core/if, libs/core/if_stub) + {len(boards)} non-Renesas board(s) "
            f"[{', '.join(boards) if boards else 'none'}]"
        )
        print(
            f"  new violations: {len(new_findings)} | "
            f"baselined pre-existing findings: {len(baselined)} "
            f"({len(KNOWN_BASELINE_FINDINGS)} unique keys) | "
            f"stale baseline entries: {len(stale)}"
        )

        if args.audit or args.strict:
            print("\nPre-existing RA8/Armv8-M couplings in untouched libs/fw_* (shrinking baseline):")
            seen_keys: set[tuple[str, str, str]] = set()
            for f in baselined:
                if f.key() in seen_keys:
                    continue
                seen_keys.add(f.key())
                reason = KNOWN_BASELINE_FINDINGS.get(f.key(), "")
                print(f"  [BASELINE] {f.path}:{f.line} [{f.rule}] {f.token} -- {reason}")

        if new_findings:
            print("\nNEW portability violations (must fix):")
            for f in new_findings:
                print(f"  [FAIL] {f.path}:{f.line} [{f.rule}] {f.detail}")

        if stale:
            print("\nSTALE baseline entries (remove from KNOWN_BASELINE_FINDINGS):")
            for path, rule, tok in stale:
                print(f"  [STALE] {path} [{rule}] {tok}")

    if new_findings or stale:
        return 1
    if args.strict and baselined:
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
