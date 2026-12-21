# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Repository build and dependency graph parser for CI target selection."""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path

UNIVERSAL_APP_MODULES: tuple[str, ...] = (
    "libs/fw_core",
    "libs/ra8_hal",
    "libs/ra8_usb_pal",
    "libs/ra8_net_pal",
    "libs/fw_secure_app",
    "libs/ra8_nsc",
    "libs/if",
    "libs/if_ra8_cgc",
    "libs/if_ra8_gpt",
)

_INCLUDE_RE = re.compile(r'#\s*include\s*[<"]([^>"]+)[>"]')
_ZIG_IMPORT_RE = re.compile(r'@import\(\s*"([^"]+)"\s*\)')
_ZON_PATH_RE = re.compile(r'\.path\s*=\s*"([^"]+)"')
_ZON_STR_LIST_RE = lambda key: re.compile(rf'\.{re.escape(key)}\s*=\s*\.\{{([^}}]*)\}}', re.DOTALL)
_ZON_FIELD_RE = lambda key: re.compile(rf'^\s*\.{re.escape(key)}\s*=\s*"([^"]+)"', re.MULTILINE)


@dataclass
class ExampleSpec:
    """Metadata parsed from an example's app.zon."""

    name: str
    board: str
    rel_dir: str
    libs: set[str] = field(default_factory=set)
    extra_srcs: set[str] = field(default_factory=set)


@dataclass
class TestTargetSpec:
    """Host test target and its test case names."""

    cmake_target: str
    ctest_names: set[str] = field(default_factory=set)
    source_paths: set[str] = field(default_factory=set)
    modules: set[str] = field(default_factory=set)


@dataclass
class RepoGraph:
    """Parsed reverse-dependency graph of modules, host tests, and EIL examples."""

    repo_root: Path
    modules: set[str]
    header_to_modules: dict[str, set[str]]
    module_rdeps: dict[str, set[str]]
    examples_by_dir: dict[str, ExampleSpec]
    examples_by_name: dict[str, ExampleSpec]
    smoke_apps: dict[str, list[str]]
    test_targets: dict[str, TestTargetSpec]
    source_to_tests: dict[str, set[str]]
    module_to_tests: dict[str, set[str]]


@dataclass
class _TestRegistry:
    """Mutable accumulator used while collecting host test definitions."""

    repo_root: Path
    modules: set[str]
    header_to_modules: dict[str, set[str]]
    aux_headers: dict[str, list[Path]]
    test_targets: dict[str, TestTargetSpec] = field(default_factory=dict)
    source_to_tests: dict[str, set[str]] = field(default_factory=dict)
    module_to_tests: dict[str, set[str]] = field(default_factory=dict)

    def ensure_ctest(self, target_name: str, ctest_name: str) -> None:
        spec = self.test_targets.setdefault(target_name, TestTargetSpec(cmake_target=target_name))
        spec.ctest_names.add(ctest_name)

    def register_source(self, target_name: str, rel_src: str) -> None:
        spec = self.test_targets.setdefault(target_name, TestTargetSpec(cmake_target=target_name))
        spec.source_paths.add(rel_src)
        self.source_to_tests.setdefault(rel_src, set()).add(target_name)
        src_path = self.repo_root / rel_src
        if not src_path.is_file():
            return
        pending = parse_c_includes(src_path)
        seen_headers: set[str] = set()
        while pending:
            hdr = pending.pop()
            if hdr in seen_headers:
                continue
            seen_headers.add(hdr)
            for mod in self.header_to_modules.get(hdr, ()):
                spec.modules.add(mod)
                self.module_to_tests.setdefault(mod, set()).add(target_name)
            for hdr_path in self.aux_headers.get(hdr, ()):
                for nested_hdr in parse_c_includes(hdr_path):
                    if nested_hdr not in seen_headers:
                        pending.append(nested_hdr)


def resolve_module_name(name: str, modules: set[str]) -> str | None:
    """Resolve a short library name to ``libs/<name>`` or ``apps/shared_libs/<name>``."""
    for prefix in ("libs/", "apps/shared_libs/"):
        candidate = f"{prefix}{name}"
        if candidate in modules:
            return candidate
    return None


def parse_c_includes(path: Path) -> list[str]:
    """Extract header basenames from ``#include`` directives in a C/C++/header file."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    return [Path(m.group(1)).name for m in _INCLUDE_RE.finditer(text)]


def _parse_smoke_apps(repo_root: Path) -> dict[str, list[str]]:
    """Extract default EIL smoke app lists from ``scripts/emu/smoke.sh``."""
    smoke_map: dict[str, list[str]] = {
        "ek-ra8d2": ["blink"],
        "fpb-ra8e1": ["blink_fpb_ra8e1"],
        "fpb-ra4t1": ["blink_fpb_ra4t1"],
    }
    smoke_path = repo_root / "scripts/emu/smoke.sh"
    if not smoke_path.is_file():
        return smoke_map
    text = smoke_path.read_text(encoding="utf-8", errors="replace")
    ek_m = re.search(r'if \[ "\$\{#apps\[@\]\}" -eq 0 \]; then\s+apps=\(([^)]+)\)', text)
    if ek_m:
        smoke_map["ek-ra8d2"] = [tok.strip() for tok in ek_m.group(1).split() if tok.strip()]
    for board_flag in ("fpb-ra8e1", "fpb-ra4t1"):
        m = re.search(rf'smoke_run_single_target\s+"{re.escape(board_flag)}"\s+"[^"]*::([^"]+)"', text)
        if m:
            smoke_map[board_flag] = [m.group(1)]
    return smoke_map


def _collect_module_headers(
    repo_root: Path,
) -> tuple[set[str], dict[str, set[str]], dict[str, set[str]]]:
    """Discover modules under ``libs/`` and ``apps/shared_libs/`` and index their headers."""
    modules: set[str] = set()
    header_to_modules: dict[str, set[str]] = {}
    own_headers: dict[str, set[str]] = {}
    for parent in ("libs", "apps/shared_libs"):
        base = repo_root / parent
        if not base.is_dir():
            continue
        for mod_dir in sorted(base.iterdir()):
            if not mod_dir.is_dir() or mod_dir.name in ("third_party", "README.md"):
                continue
            rel_mod = f"{parent}/{mod_dir.name}"
            modules.add(rel_mod)
            hdrs: set[str] = set()
            for subdir in ("inc", "src"):
                d = mod_dir / subdir
                if d.is_dir():
                    for h in d.rglob("*.h"):
                        hdrs.add(h.name)
                        header_to_modules.setdefault(h.name, set()).add(rel_mod)
            own_headers[rel_mod] = hdrs
    return modules, header_to_modules, own_headers


def _collect_module_deps(
    repo_root: Path,
    mod_rel: str,
    modules: set[str],
    header_to_modules: dict[str, set[str]],
    own_headers: dict[str, set[str]],
) -> set[str]:
    """Return direct module dependencies for ``mod_rel`` from build.zig.zon and includes."""
    mod_dir = repo_root / mod_rel
    deps: set[str] = set()
    zon_path = mod_dir / "build.zig.zon"
    if zon_path.is_file():
        zon_text = zon_path.read_text(encoding="utf-8", errors="replace")
        for m in _ZON_PATH_RE.finditer(zon_text):
            dep_mod = resolve_module_name(Path(m.group(1)).name, modules)
            if dep_mod and dep_mod != mod_rel:
                deps.add(dep_mod)
    for src_file in mod_dir.rglob("*"):
        if not src_file.is_file():
            continue
        if "tests" in src_file.relative_to(mod_dir).parts or "build" in src_file.parts:
            continue
        if src_file.suffix == ".zig":
            try:
                zig_text = src_file.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            for imp in _ZIG_IMPORT_RE.findall(zig_text):
                if imp in ("std", "builtin", "root") or imp.endswith(".zig"):
                    continue
                if (dep_mod := resolve_module_name(imp, modules)) and dep_mod != mod_rel:
                    deps.add(dep_mod)
            continue
        if src_file.suffix not in (".c", ".h", ".cpp", ".cc"):
            continue
        for hdr in parse_c_includes(src_file):
            if hdr in own_headers.get(mod_rel, ()):
                continue
            for dep_mod in header_to_modules.get(hdr, ()):
                if dep_mod != mod_rel:
                    deps.add(dep_mod)
    return deps


def _expand_transitive_app_libs(libs: set[str], modules: set[str]) -> None:
    """Add transitive library dependencies required by shared Zig/C libraries."""
    expansions: tuple[tuple[tuple[str, ...], tuple[str, ...]], ...] = (
        (("apps/shared_libs/fw_comic",), ("fw_unarch",)),
        (("apps/shared_libs/fw_epub",), ("fw_xml",)),
        (("apps/shared_libs/fw_reflow", "apps/shared_libs/fw_rabook_compile"), ("fw_jpeg", "fw_gfx", "fw_imgdec", "fw_mem")),
        (("libs/fw_camera",), ("ra8_io", "fw_jpeg")),
    )
    for triggers, extras in expansions:
        if any(t in libs for t in triggers):
            for extra in extras:
                if mod := resolve_module_name(extra, modules):
                    libs.add(mod)


def _parse_single_example(
    repo_root: Path,
    zon_file: Path,
    modules: set[str],
    header_to_modules: dict[str, set[str]],
) -> ExampleSpec:
    """Parse one example ``app.zon`` into an ExampleSpec."""
    rel_dir = zon_file.parent.relative_to(repo_root).as_posix()
    text = zon_file.read_text(encoding="utf-8", errors="replace")
    name_m = _ZON_FIELD_RE("name").search(text)
    name = name_m.group(1).strip() if name_m else zon_file.parent.name
    board_m = _ZON_FIELD_RE("board").search(text)
    board = (board_m.group(1).strip() if board_m else "ek_ra8d2").replace("_", "-")
    libs: set[str] = set()
    extra_srcs: set[str] = set()
    for field_name in ("libs", "off_target_libs", "zig_libraries"):
        for m in _ZON_STR_LIST_RE(field_name).finditer(text):
            for tok in re.findall(r'"([^"]+)"', m.group(1)):
                if mod := resolve_module_name(tok, modules):
                    libs.add(mod)
    for m in _ZON_STR_LIST_RE("extra_srcs").finditer(text):
        for tok in re.findall(r'"([^"]+)"', m.group(1)):
            cleaned = tok.lstrip("./")
            if cleaned and not cleaned.startswith("/"):
                extra_srcs.add(cleaned)
    for uni in UNIVERSAL_APP_MODULES:
        if uni in modules:
            libs.add(uni)
    board_mod = f"libs/ra8_board_{board.replace('-', '_')}"
    if board_mod in modules:
        libs.add(board_mod)
    _expand_transitive_app_libs(libs, modules)
    src_dir = zon_file.parent / "src"
    if src_dir.is_dir():
        for cfile in src_dir.rglob("*.c"):
            for hdr in parse_c_includes(cfile):
                libs.update(header_to_modules.get(hdr, ()))
    return ExampleSpec(name=name, board=board, rel_dir=rel_dir, libs=libs, extra_srcs=extra_srcs)


def _collect_test_targets(
    repo_root: Path,
    modules: set[str],
    header_to_modules: dict[str, set[str]],
    aux_headers: dict[str, list[Path]],
) -> _TestRegistry:
    """Discover host test targets and map them to source files and modules."""
    reg = _TestRegistry(repo_root=repo_root, modules=modules, header_to_modules=header_to_modules, aux_headers=aux_headers)
    for mod in sorted(modules):
        if (repo_root / mod / "build.zig").is_file():
            mod_name = Path(mod).name
            tgt = f"{mod_name}_zig_library"
            reg.ensure_ctest(tgt, f"{mod_name}_zig_tests")
            reg.test_targets[tgt].modules.add(mod)
            reg.module_to_tests.setdefault(mod, set()).add(tgt)
    for auto_root in (repo_root / "tests", repo_root / "apps/board/stand_alone", repo_root / "apps/shared_libs"):
        if not auto_root.is_dir():
            continue
        for cfile in sorted(auto_root.rglob("test_*.c")):
            if "build" in cfile.parts:
                continue
            rel_c = cfile.relative_to(repo_root).as_posix()
            if auto_root.name != "tests" and "/tests/src/" not in rel_c:
                continue
            if auto_root.name == "tests" and "/src/" not in rel_c:
                continue
            reg.ensure_ctest(cfile.stem, cfile.stem)
            reg.register_source(cfile.stem, rel_c)
    for auto_root in (repo_root / "tests", repo_root / "libs", repo_root / "apps/shared_libs"):
        if not auto_root.is_dir():
            continue
        for zfile in sorted(auto_root.rglob("*.zig")):
            if "build" in zfile.parts or ".zig-cache" in zfile.parts or "zig-out" in zfile.parts:
                continue
            name = zfile.stem
            if not (name.endswith("_test") or name.startswith(("test_", "fuzz_"))):
                continue
            rel_z = zfile.relative_to(repo_root).as_posix()
            if auto_root.name != "tests" and "/tests/" not in rel_z:
                continue
            reg.ensure_ctest(name, name)
            reg.source_to_tests.setdefault(rel_z, set()).add(name)
            try:
                ztext = zfile.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            for imp in _ZIG_IMPORT_RE.findall(ztext):
                if imp in ("std", "builtin", "root") or imp.endswith(".zig"):
                    continue
                if dep_mod := resolve_module_name(imp, modules):
                    reg.test_targets[name].modules.add(dep_mod)
                    reg.module_to_tests.setdefault(dep_mod, set()).add(name)
    if (repo_root / "libs/ra8_board_ra8p1").is_dir():
        reg.ensure_ctest("ra8_board_ra8p1_prefixed_zig_library", "test_ra8_board_ra8p1_cov")
        reg.module_to_tests.setdefault("libs/ra8_board_ra8p1", set()).update({
            "ra8_board_ra8p1_prefixed_zig_library", "test_ra8_board_ra8p1_cov", "test_ra8_npu", "test_ra8_npu_loader"
        })
        reg.ensure_ctest("test_ra8_npu", "test_ra8_npu")
        reg.ensure_ctest("test_ra8_npu_loader", "test_ra8_npu_loader")
    return reg


def build_repo_graph(repo_root: Path) -> RepoGraph:
    """Build the complete module, example, and host-test dependency graph."""
    modules, header_to_modules, own_headers = _collect_module_headers(repo_root)
    module_rdeps: dict[str, set[str]] = {}
    for mod_rel in sorted(modules):
        for dep_mod in _collect_module_deps(repo_root, mod_rel, modules, header_to_modules, own_headers):
            module_rdeps.setdefault(dep_mod, set()).add(mod_rel)
    examples_by_dir: dict[str, ExampleSpec] = {}
    examples_by_name: dict[str, ExampleSpec] = {}
    ex_root = repo_root / "examples"
    if ex_root.is_dir():
        for zon_file in sorted(ex_root.rglob("app.zon")):
            if "build" in zon_file.parts or "_unsupported" in zon_file.parts:
                continue
            spec = _parse_single_example(repo_root, zon_file, modules, header_to_modules)
            examples_by_dir[spec.rel_dir] = spec
            examples_by_name[spec.name] = spec
    aux_headers: dict[str, list[Path]] = {}
    for parent in ("examples", "apps/board"):
        base = repo_root / parent
        if base.is_dir():
            for h in base.rglob("*.h"):
                if "build" not in h.parts:
                    aux_headers.setdefault(h.name, []).append(h)
    reg = _collect_test_targets(repo_root, modules, header_to_modules, aux_headers)
    return RepoGraph(
        repo_root=repo_root, modules=modules, header_to_modules=header_to_modules, module_rdeps=module_rdeps,
        examples_by_dir=examples_by_dir, examples_by_name=examples_by_name, smoke_apps=_parse_smoke_apps(repo_root),
        test_targets=reg.test_targets, source_to_tests=reg.source_to_tests, module_to_tests=reg.module_to_tests,
    )
