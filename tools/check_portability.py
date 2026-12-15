#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""ADR-0027 / RA8FW-301 two-tier portability and naming gate.

Enforces the two-tier classification published in libs/README.md:

  1. Naming & inventory check.
     - Every `portable` library MUST use the `fw_*` prefix (except the
       neutral interface seams `if` and `if_stub`).
     - Every `RA8-only` or `port-through-interface` library MUST keep its
       `ra8_*` or `if_ra8_*` name.
     - Every non-third-party directory under `libs/` and `apps/shared_libs/`
       MUST be registered in the `## Portability` table.
  2. Compatibility-alias rejection.
     - Forbids coexisting `ra8_<x>`/`ra8_zig_<x>` and `fw_<x>` directories,
       shim headers (`ra8_<x>.h` forwarding to `fw_<x>`), or alias Zig exports.
  3. Import-edge check. Every `portable` library may import/include only
     other `portable` libraries, `if`/`if_stub`, and the standard library;
     any reference to an `RA8-only`, `port-through-interface`, `ra8_*`,
     `if_ra8_*`, or vendor SDK (FSP, BSP, CMSIS) module/header fails.
  4. Syntax & cross-target compile check (`zig ast-check` + host/riscv32/thumbv7em
     `zig cc`, plus optional `--image-builds`).

Usage:
  python3 tools/check_portability.py                  # gate; exit 0 clean, 1 findings
  python3 tools/check_portability.py --image-builds   # + real freestanding builds
  python3 tools/check_portability.py --image-builds fw_core
  python3 tools/check_portability.py --self-test
"""

from __future__ import annotations

import argparse
import concurrent.futures
import contextlib
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
ZIG = os.environ.get("RA8_ZIG", "zig")
README = REPO / "libs" / "README.md"
VENDORED_DIRS = {"netxduo", "threadx", "third_party", "vendored", "external", "freertos"}
SKIP_DIRS = VENDORED_DIRS | {".git", ".zig-cache", "zig-out", "zig-pkg"}

INCLUDE_RE = re.compile(r"^\s*#\s*include\s*[<\"]([^\">\n]+)[\">]", re.MULTILINE)
IMPORT_RE = re.compile(r"@import\(\s*\"([^\"]+)\"\s*\)")
BUILD_DEP_RE = re.compile(
    r'(?:b\.(?:lazy)?[Dd]ependency|\.(?:module|artifact|path))\(\s*"([^"]+)"'
)
ZON_DEP_KEY_RE = re.compile(r"^\s*\.([A-Za-z0-9_]+)\s*=\s*\.\{", re.MULTILINE)
ZON_PATH_RE = re.compile(r'\.path\s*=\s*"([^"]+)"')
VENDOR_RE = re.compile(r"(?i)(fsp_|bsp_|cmsis|core_cm[0-9]|hal_data|r_ioport)")

TARGETS = {
    "host": {},
    "riscv32": {"target": "riscv32-freestanding-eabi", "stubs": True},
    "thumbv7em": {"target": "thumb-freestanding-eabi", "mcpu": "cortex_m4", "stubs": True},
}
STUB_DIR = REPO / "tools" / "portability_gate_libc"
_FINDINGS_PREVIEW_LIMIT = 80
PORTABLE_NAME_EXCEPTIONS = {"if", "if_stub"}
# ARMv8-M SCS/MPU/ITM/SAU PPB MMIO (0xE000_E010..0xE000_EF34) and arch/armv8m
# architectural primitives permitted specifically for fw_rtos / fw_rtos (plus fw_core / fw_rpc).
PORTABLE_ARCH_MMIO_LIBS = {"fw_rtos", "fw_rtos", "fw_core", "fw_core", "fw_rpc", "fw_rpc"}
ARCH_SCS_MMIO_RE = re.compile(r"\b0x[Ee]000_?[Ee0][0-9a-fA-F]{3}\b")


def parse_table(readme_text: str) -> dict[str, str]:
    """Parse the ## Portability table: {entry_name: class}."""
    lines = readme_text.splitlines()
    start = None
    for i, line in enumerate(lines):
        if line.strip() == "## Portability":
            start = i
            break
    if start is None:
        raise SystemExit("gate: no '## Portability' heading in libs/README.md")
    table: dict[str, str] = {}
    row_re = re.compile(r"^\|\s*`([^`]+)`\s*\|\s*(portable|port-through-interface|RA8-only)\s*\|")
    for line in lines[start + 1 :]:
        if line.startswith("#"):
            break
        m = row_re.match(line)
        if m:
            table[m.group(1)] = m.group(2)
    if not table:
        raise SystemExit("gate: no classification rows parsed from libs/README.md")
    return table


def base_lib_name(entry: str) -> str:
    return entry.rsplit("/", maxsplit=1)[-1]


def resolve_lib_dir(repo: Path, entry: str) -> Path:
    if "/" in entry:
        return repo / entry
    cand = repo / "libs" / entry
    if cand.is_dir():
        return cand
    shared = repo / "apps" / "shared_libs" / entry
    if shared.is_dir():
        return shared
    return cand


def check_naming_and_inventory(table: dict[str, str], repo: Path = REPO) -> list[str]:
    """Enforce ADR-0027 two-tier naming and 100% directory registration."""
    findings: list[str] = []
    for entry, cls in sorted(table.items()):
        name = base_lib_name(entry)
        if cls == "portable":
            if not (name.startswith("fw_") or name in PORTABLE_NAME_EXCEPTIONS):
                findings.append(
                    f"{entry}: portable library must use 'fw_*' prefix (got '{name}')"
                )
        else:
            if not (name.startswith("ra8_") or name.startswith("if_ra8_")):
                findings.append(
                    f"{entry}: {cls} library must keep 'ra8_*' or 'if_ra8_*' prefix (got '{name}')"
                )

    libs_dir = repo / "libs"
    if libs_dir.is_dir():
        for d in sorted(libs_dir.iterdir()):
            if not d.is_dir() or d.name.startswith(".") or d.name in VENDORED_DIRS:
                continue
            if d.name not in table and f"libs/{d.name}" not in table:
                findings.append(
                    f"libs/{d.name}: library directory missing from libs/README.md ## Portability table"
                )

    shared_dir = repo / "apps" / "shared_libs"
    if shared_dir.is_dir():
        for d in sorted(shared_dir.iterdir()):
            if not d.is_dir() or d.name.startswith(".") or d.name in VENDORED_DIRS:
                continue
            rel = f"apps/shared_libs/{d.name}"
            if rel not in table and d.name not in table:
                findings.append(
                    f"{rel}: library directory missing from libs/README.md ## Portability table"
                )

    return findings


def check_compat_aliases(table: dict[str, str], repo: Path = REPO) -> list[str]:
    """Reject compatibility aliases between retired `ra8_*` and new `fw_*` names."""
    findings: list[str] = []
    shim_h_re = re.compile(r'^\s*#\s*include\s*[<"]fw_[A-Za-z0-9_./]+[>"]', re.MULTILINE)

    for parent in (repo / "libs", repo / "apps" / "shared_libs"):
        if not parent.is_dir():
            continue
        names = {d.name for d in parent.iterdir() if d.is_dir() and not d.name.startswith(".")}
        for name in sorted(names):
            if not name.startswith("fw_"):
                continue
            stem = name[len("fw_") :]
            for legacy in (f"ra8_{stem}", f"ra8_zig_{stem}", f"zig_{stem}", stem):
                if legacy in names:
                    rel_p = parent.relative_to(repo).as_posix()
                    findings.append(
                        f"{rel_p}/{legacy}: compatibility alias directory beside {rel_p}/{name}"
                    )

    for entry, cls in sorted(table.items()):
        if cls != "portable":
            continue
        lib_dir = resolve_lib_dir(repo, entry)
        if not lib_dir.is_dir():
            continue
        name = base_lib_name(entry)
        if not name.startswith("fw_"):
            continue
        stem = name[len("fw_") :]
        legacy_names = (f"ra8_{stem}", f"ra8_zig_{stem}", f"zig_{stem}", stem)
        for f in portable_sources(lib_dir):
            if f.suffix == ".h" and re.match(
                rf"^(?:ra8_(?:zig_)?|zig_)?{re.escape(stem)}(?:_|\.h$)", f.name
            ):
                try:
                    txt = f.read_text(encoding="utf-8", errors="replace")
                except OSError:
                    continue
                if shim_h_re.search(txt) and len(txt.splitlines()) <= 25:
                    findings.append(f"{f}: compatibility alias header for {name}")
            elif f.name == "build.zig":
                try:
                    txt = f.read_text(encoding="utf-8", errors="replace")
                except OSError:
                    continue
                for legacy in legacy_names:
                    if re.search(rf'(?:\.name\s*=\s*|addModule\(\s*)"{re.escape(legacy)}"', txt):
                        findings.append(f"{f}: compatibility alias export '{legacy}' alongside '{name}'")

    return findings


def forbidden_header(_name: str, header: str, nonportable: list[str]) -> str | None:
    """Return a violation reason if a C include names a non-portable or vendor header."""
    first = header.split("/", maxsplit=1)[0]
    stem = first.removesuffix(".h")
    for lib in nonportable:
        lib_base = base_lib_name(lib)
        if header.startswith(lib_base + "/") or first == lib_base:
            return f"non-portable library {lib_base}"
        if stem == lib_base or stem.startswith(lib_base + "_"):
            return f"non-portable library {lib_base}"
    m = VENDOR_RE.search(header)
    if m:
        return f"vendor SDK header ({m.group(1)})"
    return None


def _extract_dep_roots(ref: str) -> list[str]:
    """Extract candidate library directory/package roots from a Zig dep or relative path."""
    parts = [p for p in ref.replace("\\", "/").split("/") if p and p not in (".", "..")]
    if not parts:
        return []
    roots = [parts[0]]
    for idx, part in enumerate(parts):
        if part in ("libs", "shared_libs") and idx + 1 < len(parts):
            roots.append(parts[idx + 1])
    if len(parts) == 1 or ref.startswith(("./", "../")):
        roots.append(parts[-1])
    return list(dict.fromkeys(roots))


def scan_file(path: Path, lib: str, nonportable: list[str]) -> list[str]:
    """Scan one C/header/Zig/ZON file under a portable library for forbidden edges."""
    findings: list[str] = []
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        return [f"{path}: unreadable ({exc})"]
    nonportable_bases = {base_lib_name(x) for x in nonportable}
    if path.suffix in (".c", ".h"):
        for m in INCLUDE_RE.finditer(text):
            why = forbidden_header(lib, m.group(1).strip(), nonportable)
            if why:
                line = text.count("\n", 0, m.start()) + 1
                findings.append(f"{path}:{line}: includes {m.group(1).strip()} ({why})")
    elif path.suffix == ".zig":
        for m in IMPORT_RE.finditer(text):
            imp = m.group(1)
            if imp.startswith(("./", "../")):
                continue
            imp_root = imp.split("/", maxsplit=1)[0]
            if imp_root in nonportable_bases:
                line = text.count("\n", 0, m.start()) + 1
                findings.append(f"{path}:{line}: imports {imp} (non-portable library {imp_root})")
                continue
            vm = VENDOR_RE.search(imp)
            if vm:
                line = text.count("\n", 0, m.start()) + 1
                findings.append(
                    f"{path}:{line}: imports {imp} (vendor SDK module {vm.group(1)})"
                )
        if base_lib_name(lib) not in PORTABLE_ARCH_MMIO_LIBS:
            for m in ARCH_SCS_MMIO_RE.finditer(text):
                line = text.count("\n", 0, m.start()) + 1
                findings.append(
                    f"{path}:{line}: ARMv8-M SCS/MPU MMIO {m.group(0)} only allowed in fw_rtos/fw_core/fw_rpc"
                )
        if path.name == "build.zig":
            for m in BUILD_DEP_RE.finditer(text):
                ref = m.group(1)
                line = text.count("\n", 0, m.start()) + 1
                hit = next((r for r in _extract_dep_roots(ref) if r in nonportable_bases), None)
                if hit:
                    findings.append(f"{path}:{line}: build.zig references {ref} (non-portable library {hit})")
                    continue
                vm = VENDOR_RE.search(ref)
                if vm:
                    findings.append(f"{path}:{line}: build.zig references {ref} (vendor SDK {vm.group(1)})")
    elif path.name == "build.zig.zon":
        for m in ZON_DEP_KEY_RE.finditer(text):
            key = m.group(1)
            if key in nonportable_bases:
                line = text.count("\n", 0, m.start()) + 1
                findings.append(f"{path}:{line}: build.zig.zon dependency .{key} (non-portable library {key})")
        for m in ZON_PATH_RE.finditer(text):
            ref = m.group(1)
            line = text.count("\n", 0, m.start()) + 1
            hit = next((r for r in _extract_dep_roots(ref) if r in nonportable_bases), None)
            if hit:
                findings.append(f"{path}:{line}: build.zig.zon path {ref} (non-portable library {hit})")
    return findings


def portable_sources(lib_dir: Path) -> list[Path]:
    """Return every C, header, Zig, and build.zig.zon file under `lib_dir`, skipping vendored trees."""
    files: list[Path] = []
    for root, dirs, names in os.walk(lib_dir):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        files.extend(
            Path(root) / name
            for name in names
            if name.endswith((".c", ".h", ".zig")) or name == "build.zig.zon"
        )
    return files


def collect_inc_dirs(portable_entries: list[str], repo: Path = REPO) -> list[str]:
    """Collect public and internal include directories for portable libraries."""
    incs: list[str] = []
    seen_if = False
    for entry in portable_entries:
        d = resolve_lib_dir(repo, entry)
        if base_lib_name(entry) == "if":
            seen_if = True
        for sub in ("inc", "src"):
            p = d / sub
            if p.is_dir():
                incs.append(str(p))
    p = repo / "libs" / "if" / "inc"
    if p.is_dir() and not seen_if:
        incs.append(str(p))
    return incs


def run(
    cmd: list[str],
    cwd: Path | None = None,
    timeout: int = 120,
    env: dict[str, str] | None = None,
) -> tuple[int, str]:
    """Run a fixed toolchain command and return ``(returncode, combined_output)``."""
    try:
        proc = subprocess.run(  # noqa: S603
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            cwd=cwd,
            env=env,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 2, str(exc)
    else:
        return proc.returncode, proc.stdout + proc.stderr


IMAGE_TARGETS = (
    ("riscv32", ("-Dtarget=riscv32-freestanding-none",)),
    ("thumbv7em", ("-Dtarget=thumb-freestanding-eabi", "-Dcpu=cortex_m4")),
)


def image_build_phase(libs: list[str], build_zig_entries: list[str], repo: Path = REPO) -> list[str]:
    """Build the named portable libraries' real freestanding images."""
    by_base = {base_lib_name(e): e for e in build_zig_entries}
    resolved: list[str] = []
    unknown: list[str] = []
    for lib in libs:
        if lib in build_zig_entries:
            resolved.append(lib)
        elif lib in by_base:
            resolved.append(by_base[lib])
        else:
            unknown.append(lib)
    if unknown:
        return [f"gate: --image-builds names portable libraries without a build.zig: {', '.join(unknown)}"]
    tmp_root = Path(tempfile.gettempdir())
    lcache = tmp_root / "ra8-gate-cache"
    gcache = tmp_root / "ra8-gate-global-cache"
    env = dict(os.environ)
    if not env.get("ZIG_GLOBAL_CACHE_DIR"):
        env["ZIG_GLOBAL_CACHE_DIR"] = str(gcache)
    findings: list[str] = []
    for entry in resolved:
        d = resolve_lib_dir(repo, entry)
        for tname, extra in IMAGE_TARGETS:
            cmd = [ZIG, "build", "-Doptimize=ReleaseSmall", *extra, "--cache-dir", str(lcache)]
            code, out = run(cmd, cwd=d, env=env, timeout=600)
            if code == 0:
                print(f"gate: image build {entry} {tname}: clean")
            else:
                print(f"gate: image build {entry} {tname}: FAILED (exit {code})")
                findings.append(f"{entry}: {tname} freestanding image build failed (exit {code})")
                findings.extend(f"    {line}" for line in out.strip().splitlines()[-12:])
    return findings


def _check_zig_ast(zig_files: list[Path]) -> list[str]:
    if not zig_files:
        return []
    findings: list[str] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda f: (f, run([ZIG, "ast-check", str(f)])[0]), zig_files))
    for f, code in results:
        if code != 0:
            findings.append(f"{f}: zig ast-check failed (exit {code})")
    print(f"gate: zig ast-check {len(zig_files)} files")
    return findings


def _compile_c_file(args: tuple[Path, list[str], Path, str]) -> tuple[Path, int]:
    src, base_cmd, objdir, target_name = args
    obj = objdir / f"{src.stem}-{target_name}.o"
    return src, run([*base_cmd, "-o", str(obj), str(src)])[0]


def _check_c_compiles(c_files: list[Path], portable: list[str], repo: Path = REPO) -> list[str]:
    if not c_files:
        return []
    incs = collect_inc_dirs(portable, repo=repo)
    objdir = Path(tempfile.gettempdir()) / "ra8-gate-objs"
    objdir.mkdir(parents=True, exist_ok=True)
    findings: list[str] = []
    for name, opts in TARGETS.items():
        cmd = [ZIG, "cc", "-c", "-std=c2x", "-include", "stdbool.h"]
        target = opts.get("target")
        if target:
            cmd += ["-target", str(target)]
        if opts.get("mcpu"):
            cmd += ["-mcpu=" + str(opts["mcpu"])]
        cmd += [f"-I{d}" for d in incs]
        if opts.get("stubs"):
            cmd += [f"-I{repo / 'tools' / 'portability_gate_libc'}"]
        bad = 0
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            work = [(f, cmd, objdir, name) for f in c_files]
            results = list(pool.map(_compile_c_file, work))
        for f, code in results:
            if code != 0:
                findings.append(f"{f}: zig cc compile {name} failed (exit {code})")
                bad += 1
        print(f"gate: c compile {name}: {len(c_files) - bad}/{len(c_files)} clean")
    return findings


def _scan_portable_libs(
    portable: list[str], nonportable: list[str], repo: Path = REPO
) -> tuple[list[str], list[Path], list[Path], list[str]]:
    findings: list[str] = []
    zig_files: list[Path] = []
    c_files: list[Path] = []
    build_zig_libs: list[str] = []
    for entry in portable:
        d = resolve_lib_dir(repo, entry)
        if not d.is_dir():
            findings.append(f"{entry}: table row has no directory")
            continue
        if (d / "build.zig").exists():
            build_zig_libs.append(entry)
        for f in portable_sources(d):
            rel_parts = f.relative_to(d).parts
            is_test_or_stub = "teststub" in rel_parts or "tests" in rel_parts
            if not is_test_or_stub:
                findings.extend(scan_file(f, entry, nonportable))
            if f.suffix == ".zig" and not is_test_or_stub:
                zig_files.append(f)
            elif f.suffix == ".c" and not is_test_or_stub:
                c_files.append(f)
    return findings, zig_files, c_files, build_zig_libs


def main() -> int:
    ap = argparse.ArgumentParser(description="ADR-0027 / RA8FW-301 portability & naming gate")
    ap.add_argument("--self-test", action="store_true")
    ap.add_argument("--repo", type=Path, default=None, help="Repository root (default: parent of tools/)")
    ap.add_argument(
        "--image-builds",
        nargs="*",
        metavar="LIB",
        default=None,
        help=(
            "also build the named portable libraries' real freestanding images "
            "(default: every portable library with a build.zig); slow"
        ),
    )
    args = ap.parse_args()
    if args.self_test:
        return self_test()

    repo = args.repo.resolve() if args.repo else REPO
    readme = repo / "libs" / "README.md"
    table = parse_table(readme.read_text(encoding="utf-8"))
    portable = sorted(n for n, c in table.items() if c == "portable")
    nonportable = sorted(set(table) - set(portable))
    print(f"gate: {len(table)} rows; {len(portable)} portable, {len(nonportable)} non-portable")

    findings = check_naming_and_inventory(table, repo)
    findings.extend(check_compat_aliases(table, repo))
    scan_findings, zig_files, c_files, build_zig_libs = _scan_portable_libs(portable, nonportable, repo=repo)
    findings.extend(scan_findings)
    print(
        f"gate: edge scan {len(portable)} portable libs "
        f"({len(zig_files)} zig, {len(c_files)} c files)"
    )

    findings.extend(_check_zig_ast(zig_files))
    findings.extend(_check_c_compiles(c_files, portable, repo=repo))

    print(f"gate: {len(build_zig_libs)} portable libs carry a build.zig")
    if args.image_builds is not None:
        findings.extend(image_build_phase(args.image_builds or build_zig_libs, build_zig_libs, repo=repo))

    if findings:
        print(f"gate: FAIL, {len(findings)} finding(s):")
        for f in findings[:_FINDINGS_PREVIEW_LIMIT]:
            print(f"  {f}")
        if len(findings) > _FINDINGS_PREVIEW_LIMIT:
            print(f"  ... and {len(findings) - _FINDINGS_PREVIEW_LIMIT} more")
        return 1
    print("gate: PASS, two-tier fw_*/ra8_* naming and portable edges hold")
    return 0


def self_test() -> int:
    """Exercise naming, inventory, compat-alias, and edge-import checks."""
    tmp = Path(tempfile.mkdtemp(prefix="ra8_gate_selftest_"))
    try:
        (tmp / "libs").mkdir(parents=True)
        readme = tmp / "libs" / "README.md"

        def write_table(rows: str) -> None:
            readme.write_text(
                "## Portability\n\n| Library | Class | Decided by |\n|---|---|---|\n" + rows,
                encoding="utf-8",
            )

        write_table(
            "| `fw_fix` | portable | self-test |\n"
            "| `fw_clean` | portable | self-test |\n"
            "| `if` | portable | self-test |\n"
            "| `ra8_hal` | RA8-only | self-test |\n"
        )
        (tmp / "libs" / "if" / "inc").mkdir(parents=True)
        (tmp / "libs" / "ra8_hal" / "inc").mkdir(parents=True)
        bad = tmp / "libs" / "fw_fix" / "src"
        bad.mkdir(parents=True)
        (bad / "bad.c").write_text('#include "ra8_hal/x.h"\n#include "cmsis.h"\n', encoding="utf-8")
        (bad / "bad.zig").write_text('const h = @import("ra8_hal");\n', encoding="utf-8")
        clean = tmp / "libs" / "fw_clean" / "src"
        clean.mkdir(parents=True)
        (clean / "ok.zig").write_text(
            'const l = @import("./ok.zig");\npub const x = l.x;\n', encoding="utf-8"
        )

        if gate_silent(tmp, readme) != 1:
            print("self-test: FAIL, expected edge violation to fail")
            return 2

        (bad / "bad.c").unlink()
        (bad / "bad.zig").unlink()
        if gate_silent(tmp, readme) != 0:
            print("self-test: FAIL, expected clean two-tier tree to pass")
            return 2

        # Naming violation: portable lib without fw_ prefix
        (tmp / "libs" / "ra8_badname" / "src").mkdir(parents=True)
        write_table(
            "| `fw_fix` | portable | self-test |\n"
            "| `fw_clean` | portable | self-test |\n"
            "| `ra8_badname` | portable | self-test |\n"
            "| `if` | portable | self-test |\n"
            "| `ra8_hal` | RA8-only | self-test |\n"
        )
        if gate_silent(tmp, readme) != 1:
            print("self-test: FAIL, expected portable ra8_badname to fail")
            return 2
        shutil.rmtree(tmp / "libs" / "ra8_badname")

        # Compat-alias violation: ra8_clean beside fw_clean
        write_table(
            "| `fw_fix` | portable | self-test |\n"
            "| `fw_clean` | portable | self-test |\n"
            "| `if` | portable | self-test |\n"
            "| `ra8_hal` | RA8-only | self-test |\n"
        )
        (tmp / "libs" / "fw_clean" / "inc").mkdir(parents=True)
        shim = tmp / "libs" / "fw_clean" / "inc" / "ra8_clean.h"
        shim.write_text('#pragma once\n#include "fw_clean.h"\n', encoding="utf-8")
        if gate_silent(tmp, readme) != 1:
            print("self-test: FAIL, expected compat-alias header to fail")
            return 2
        shim.unlink()

        if gate_silent(tmp, readme) != 0:
            print("self-test: FAIL, expected restored tree to pass")
            return 2

        # Compat-alias violation: zig_<stem> and bare <stem> in build.zig
        bz = tmp / "libs" / "fw_clean" / "build.zig"
        bz.write_text('const lib = b.addLibrary(.{ .name = "zig_clean" });\n', encoding="utf-8")
        if gate_silent(tmp, readme) != 1:
            print("self-test: FAIL, expected zig_<stem> compat-alias export to fail")
            return 2
        bz.write_text('const mod = b.addModule("clean", .{});\n', encoding="utf-8")
        if gate_silent(tmp, readme) != 1:
            print("self-test: FAIL, expected bare <stem> compat-alias export to fail")
            return 2
        bz.unlink()

        # build.zig.zon + build.zig non-portable dependency edge
        zon = tmp / "libs" / "fw_clean" / "build.zig.zon"
        zon.write_text('.dependencies = .{ .ra8_hal = .{ .path = "../ra8_hal" } },\n', encoding="utf-8")
        if gate_silent(tmp, readme) != 1:
            print("self-test: FAIL, expected build.zig.zon non-portable dep to fail")
            return 2
        zon.unlink()
        bz.write_text('const h = b.dependency("ra8_hal", .{});\n', encoding="utf-8")
        if gate_silent(tmp, readme) != 1:
            print("self-test: FAIL, expected build.zig non-portable dependency to fail")
            return 2
        bz.unlink()

        # tests/ and teststub/ skipped uniformly for both .c and .zig
        tdir = tmp / "libs" / "fw_clean" / "tests"
        tdir.mkdir(parents=True)
        (tdir / "t.c").write_text('#include "ra8_hal/x.h"\n', encoding="utf-8")
        (tdir / "t.zig").write_text('const h = @import("ra8_hal");\n', encoding="utf-8")
        if gate_silent(tmp, readme) != 0:
            print("self-test: FAIL, expected tests/ to be skipped uniformly for .c and .zig")
            return 2

        shutil.rmtree(tdir)

        # ARMv8-M SCS/MPU MMIO allowed for fw_rtos, rejected for other portable libs
        rtos_dir = tmp / "libs" / "fw_rtos" / "src"
        rtos_dir.mkdir(parents=True)
        (rtos_dir / "arch.zig").write_text("pub const syst_csr: usize = 0xE000_E010;\n", encoding="utf-8")
        write_table(
            "| `fw_fix` | portable | self-test |\n"
            "| `fw_clean` | portable | self-test |\n"
            "| `fw_rtos` | portable | self-test |\n"
            "| `if` | portable | self-test |\n"
            "| `ra8_hal` | RA8-only | self-test |\n"
        )
        if gate_silent(tmp, readme) != 0:
            print("self-test: FAIL, expected ARMv8-M SCS MMIO in fw_rtos to pass")
            return 2
        (tmp / "libs" / "fw_clean" / "src" / "mmio_leak.zig").write_text(
            "pub const syst_csr: usize = 0xE000_E010;\n", encoding="utf-8"
        )
        if gate_silent(tmp, readme) != 1:
            print("self-test: FAIL, expected ARMv8-M SCS MMIO in non-RTOS portable lib to fail")
            return 2

        print("self-test: PASS, two-tier naming, compat-alias, build.zig/.zon, fw_rtos MMIO, and uniform tests/ checks work")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    return 0


def gate_silent(repo: Path = REPO, readme: Path = README) -> int:
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        return real_gate(repo, readme)


def real_gate(repo: Path = REPO, readme: Path = README) -> int:
    table = parse_table(readme.read_text(encoding="utf-8"))
    portable = sorted(n for n, c in table.items() if c == "portable")
    nonportable = sorted(set(table) - set(portable))
    findings = check_naming_and_inventory(table, repo)
    findings.extend(check_compat_aliases(table, repo))
    scan_findings, _, _, _ = _scan_portable_libs(portable, nonportable, repo=repo)
    findings.extend(scan_findings)
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
