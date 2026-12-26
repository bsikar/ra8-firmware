# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Repository Zig build and dependency graph parser for CI target selection."""

from __future__ import annotations

import contextlib
import re
from dataclasses import dataclass, field
from pathlib import Path

UNIVERSAL_APP_MODULES: tuple[str, ...] = (
    "libs/core/fw_core",
    "libs/hal/ra8_hal",
    "libs/drivers/ra8_usb_pal",
    "libs/net/ra8_net_pal",
    "libs/security/fw_secure_app",
    "libs/security/ra8_nsc",
    "libs/core/if",
    "libs/hal/if_ra8_cgc",
    "libs/hal/if_ra8_gpt",
)

_ZIG_IMPORT_RE = re.compile(r'@import\(\s*"([^"]+)"\s*\)')
_ZON_PATH_RE = re.compile(r'\.path\s*=\s*"([^"]+)"')
_SKIP_DIR_PARTS = frozenset({"build", ".zig-cache", "zig-out"})
_BUILTIN_ZIG_IMPORTS = frozenset({"std", "builtin", "root"})
_LIBS_PART_LEN = 2
_SHARED_LIBS_PART_LEN = 3


def _zon_str_list_re(key: str) -> re.Pattern[str]:
    """Build regex matching a ZON string-list field."""
    return re.compile(rf"\.{re.escape(key)}\s*=\s*\.\{{([^}}]*)\}}", re.DOTALL)


def _zon_field_re(key: str) -> re.Pattern[str]:
    """Build regex matching a scalar ZON string field."""
    return re.compile(rf'^\s*\.{re.escape(key)}\s*=\s*"([^"]+)"', re.MULTILINE)


@dataclass
class ExampleSpec:
    """Metadata parsed from an example's app.zon and Zig sources."""

    name: str
    board: str
    rel_dir: str
    libs: set[str] = field(default_factory=set)
    extra_srcs: set[str] = field(default_factory=set)


@dataclass
class TestTargetSpec:
    """Host test target and its test case names."""

    target: str
    test_names: set[str] = field(default_factory=set)
    source_paths: set[str] = field(default_factory=set)
    modules: set[str] = field(default_factory=set)


@dataclass
class RepoGraph:
    """Parsed reverse-dependency graph of modules, host tests, and EIL examples."""

    repo_root: Path
    modules: set[str]
    module_rdeps: dict[str, set[str]]
    examples_by_dir: dict[str, ExampleSpec]
    examples_by_name: dict[str, ExampleSpec]
    smoke_apps: dict[str, list[str]]
    test_targets: dict[str, TestTargetSpec]
    source_to_tests: dict[str, set[str]]
    module_to_tests: dict[str, set[str]]


def resolve_module_name(name: str, modules: set[str]) -> str | None:
    """Resolve a short library name to ``libs/<name>`` or ``apps/shared_libs/<name>``."""
    for prefix in ("libs/core/", "libs/os/", "libs/drivers/", "libs/boards/", "libs/hal/", "libs/codecs/", "libs/net/", "libs/security/", "libs/"):
        candidate = f"{prefix}{name}"
        if candidate in modules:
            return candidate
    return None


def _is_within_root(path: Path, resolved_root: Path) -> bool:
    """Return whether ``path`` resolves inside ``resolved_root`` without escaping."""
    try:
        path.resolve(strict=True).relative_to(resolved_root)
    except (OSError, ValueError):
        return False
    return True


def _module_for_path(repo_root: Path, path: Path, modules: set[str]) -> str | None:
    """Return the owning module ``libs/<name>`` or ``apps/shared_libs/<name>`` for ``path``."""
    try:
        rel = path.resolve().relative_to(repo_root.resolve())
    except ValueError:
        return None
    parts = rel.parts
    if len(parts) >= _SHARED_LIBS_PART_LEN and parts[0] == "libs":
        cand = f"libs/{parts[1]}/{parts[2]}"
        if cand in modules:
            return cand
    if len(parts) >= _LIBS_PART_LEN and parts[0] == "libs":
        cand = f"libs/{parts[1]}"
        return cand if cand in modules else None
    return None


def parse_zig_imports(path: Path) -> list[str]:
    """Extract module and relative file targets from ``@import(...)`` in a Zig file."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    return _ZIG_IMPORT_RE.findall(text)


def parse_build_zig_zon_deps(
    repo_root: Path,
    zon_path: Path,
    modules: set[str],
) -> set[str]:
    """Extract local module dependencies declared in a ``build.zig.zon`` manifest."""
    if not zon_path.is_file():
        return set()
    try:
        zon_text = zon_path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return set()
    resolved_root = repo_root.resolve()
    deps: set[str] = set()
    for match in _ZON_PATH_RE.finditer(zon_text):
        raw = match.group(1)
        resolved = (zon_path.parent / raw).resolve()
        if not resolved.is_relative_to(resolved_root):
            continue
        dep_mod = _module_for_path(resolved_root, resolved, modules) or resolve_module_name(
            Path(raw).name, modules
        )
        if dep_mod:
            deps.add(dep_mod)
    return deps


def _trace_zig_imports(
    repo_root: Path,
    start_file: Path,
    modules: set[str],
) -> tuple[set[str], set[str]]:
    """Walk ``@import(...)`` transitively across relative ``.zig`` files.

    Returns ``(imported_modules, visited_rel_files)``.
    """
    resolved_root = repo_root.resolve()
    dep_mods: set[str] = set()
    visited_files: set[Path] = set()
    rel_files: set[str] = set()
    pending: list[Path] = [start_file.resolve()]
    while pending:
        cur = pending.pop()
        if cur in visited_files or not cur.is_relative_to(resolved_root) or not cur.is_file():
            continue
        visited_files.add(cur)
        with contextlib.suppress(ValueError):
            rel_files.add(cur.relative_to(resolved_root).as_posix())
        for imp in parse_zig_imports(cur):
            if imp in _BUILTIN_ZIG_IMPORTS:
                continue
            if imp.endswith(".zig"):
                target = (cur.parent / imp).resolve()
                if not target.is_relative_to(resolved_root):
                    continue
                if mod := _module_for_path(resolved_root, target, modules):
                    dep_mods.add(mod)
                elif target not in visited_files and target.is_file():
                    pending.append(target)
                continue
            if dep_mod := resolve_module_name(imp, modules):
                dep_mods.add(dep_mod)
    return dep_mods, rel_files


@dataclass
class _TestRegistry:
    """Mutable accumulator used while collecting host test definitions."""

    repo_root: Path
    modules: set[str]
    test_targets: dict[str, TestTargetSpec] = field(default_factory=dict)
    source_to_tests: dict[str, set[str]] = field(default_factory=dict)
    module_to_tests: dict[str, set[str]] = field(default_factory=dict)

    def ensure_test(self, target_name: str, test_name: str) -> None:
        """Ensure ``target_name`` exists and tracks ``test_name``."""
        spec = self.test_targets.setdefault(target_name, TestTargetSpec(target=target_name))
        spec.test_names.add(test_name)

    def register_zig_source(self, target_name: str, rel_src: str) -> None:
        """Register a Zig test source and resolve its transitive ``@import`` module deps."""
        spec = self.test_targets.setdefault(target_name, TestTargetSpec(target=target_name))
        spec.source_paths.add(rel_src)
        self.source_to_tests.setdefault(rel_src, set()).add(target_name)
        src_path = self.repo_root / rel_src
        if not src_path.is_file():
            return
        dep_mods, rel_files = _trace_zig_imports(self.repo_root, src_path, self.modules)
        for rel_helper in rel_files:
            if _module_for_path(self.repo_root, self.repo_root / rel_helper, self.modules) is None:
                self.source_to_tests.setdefault(rel_helper, set()).add(target_name)
        for mod in dep_mods:
            spec.modules.add(mod)
            self.module_to_tests.setdefault(mod, set()).add(target_name)


def _parse_smoke_apps(repo_root: Path) -> dict[str, list[str]]:
    """Discover EIL-enabled app lists per board from canonical ``verify.zon`` files."""
    smoke_map: dict[str, list[str]] = {
        "ek-ra8d2": [],
        "fpb-ra8e1": [],
        "fpb-ra4t1": [],
    }
    ex_root = repo_root / "examples"
    if ex_root.is_dir():
        for vz in sorted(ex_root.rglob("verify.zon")):
            if _SKIP_DIR_PARTS.intersection(vz.parts):
                continue
            text = vz.read_text(encoding="utf-8", errors="replace").replace("\r\n", "\n")
            if ".exclude =" in text or ".enabled = false" in text:
                continue
            app_name = vz.parent.name
            for board in ("ek-ra8d2", "fpb-ra8e1", "fpb-ra4t1"):
                if f'"{board}"' in text and app_name not in smoke_map[board]:
                    smoke_map[board].append(app_name)
    if not smoke_map["ek-ra8d2"]:
        smoke_map["ek-ra8d2"] = ["blink"]
    if not smoke_map["fpb-ra8e1"]:
        smoke_map["fpb-ra8e1"] = ["blink_fpb_ra8e1"]
    if not smoke_map["fpb-ra4t1"]:
        smoke_map["fpb-ra4t1"] = ["blink_fpb_ra4t1"]
    return smoke_map


def _collect_modules(repo_root: Path) -> set[str]:
    """Discover modules under ``libs/`` and ``apps/shared_libs/``."""
    modules: set[str] = set()
    for parent in ("libs/core", "libs/os", "libs/drivers", "libs/boards", "libs/hal", "libs/codecs", "libs/net", "libs/security") + ("libs",):
        base = repo_root / parent
        if not base.is_dir():
            continue
        resolved_root = repo_root.resolve()
        for mod_dir in sorted(base.iterdir()):
            if (
                not mod_dir.is_dir()
                or mod_dir.name == "third_party"
                or (parent == "libs" and mod_dir.name in {"core", "os", "drivers", "boards", "hal", "codecs", "net", "security"})
                or not _is_within_root(mod_dir, resolved_root)
            ):
                continue
            modules.add(f"{parent}/{mod_dir.name}")
    return modules


def _collect_module_deps(repo_root: Path, mod_rel: str, modules: set[str]) -> set[str]:
    """Return direct module dependencies for ``mod_rel`` from build.zig.zon and Zig imports."""
    mod_dir = repo_root / mod_rel
    deps = parse_build_zig_zon_deps(repo_root, mod_dir / "build.zig.zon", modules)
    for src_file in mod_dir.rglob("*.zig"):
        if not src_file.is_file():
            continue
        rel_parts = src_file.relative_to(mod_dir).parts
        if "tests" in rel_parts or _SKIP_DIR_PARTS.intersection(src_file.parts):
            continue
        imp_mods, _ = _trace_zig_imports(repo_root, src_file, modules)
        deps.update(imp_mods)
    deps.discard(mod_rel)
    return deps


def _expand_transitive_app_libs(libs: set[str], modules: set[str]) -> None:
    """Add transitive library dependencies required by shared Zig libraries."""
    expansions: tuple[tuple[tuple[str, ...], tuple[str, ...]], ...] = (
        (("apps/shared_libs/fw_comic",), ("fw_unarch",)),
        (("apps/shared_libs/fw_epub",), ("fw_xml",)),
        (
            ("apps/shared_libs/fw_reflow", "apps/shared_libs/fw_rabook_compile"),
            ("fw_jpeg", "fw_gfx", "fw_imgdec", "fw_mem"),
        ),
        (("libs/drivers/fw_camera",), ("ra8_io", "fw_jpeg")),
    )
    for triggers, extras in expansions:
        if any(t in libs for t in triggers):
            for extra in extras:
                if mod := resolve_module_name(extra, modules):
                    libs.add(mod)


def _collect_example_zig_deps(
    repo_root: Path,
    example_dir: Path,
    modules: set[str],
) -> set[str]:
    """Collect Zig ``build.zig.zon`` and ``src/*.zig`` ``@import`` deps for an example."""
    deps = parse_build_zig_zon_deps(repo_root, example_dir / "build.zig.zon", modules)
    src_dir = example_dir / "src"
    if not src_dir.is_dir():
        return deps
    for zfile in src_dir.rglob("*.zig"):
        if _SKIP_DIR_PARTS.intersection(zfile.parts):
            continue
        imp_mods, _ = _trace_zig_imports(repo_root, zfile, modules)
        deps.update(imp_mods)
    return deps


def _parse_single_example(repo_root: Path, zon_file: Path, modules: set[str]) -> ExampleSpec:
    """Parse one example ``app.zon``, optional ``build.zig.zon``, and Zig sources."""
    rel_dir = zon_file.parent.relative_to(repo_root).as_posix()
    text = zon_file.read_text(encoding="utf-8", errors="replace")
    name_m = _zon_field_re("name").search(text)
    name = name_m.group(1).strip() if name_m else zon_file.parent.name
    board_m = _zon_field_re("board").search(text)
    board = (board_m.group(1).strip() if board_m else "ek_ra8d2").replace("_", "-")
    libs: set[str] = set()
    extra_srcs: set[str] = set()
    for field_name in ("libs", "off_target_libs", "zig_libraries"):
        for m in _zon_str_list_re(field_name).finditer(text):
            for tok in re.findall(r'"([^"]+)"', m.group(1)):
                if mod := resolve_module_name(tok, modules):
                    libs.add(mod)
    for m in _zon_str_list_re("extra_srcs").finditer(text):
        for tok in re.findall(r'"([^"]+)"', m.group(1)):
            cleaned = tok.lstrip("./")
            if cleaned and not cleaned.startswith("/"):
                extra_srcs.add(cleaned)
    for uni in UNIVERSAL_APP_MODULES:
        if uni in modules:
            libs.add(uni)
    board_mod = f"libs/boards/ra8_board_{board.replace('-', '_')}"
    if board_mod in modules:
        libs.add(board_mod)
    libs.update(_collect_example_zig_deps(repo_root, zon_file.parent, modules))
    _expand_transitive_app_libs(libs, modules)
    return ExampleSpec(name=name, board=board, rel_dir=rel_dir, libs=libs, extra_srcs=extra_srcs)


def _collect_test_targets(repo_root: Path, modules: set[str]) -> _TestRegistry:
    """Discover Zig host test targets and map them to source files and modules."""
    reg = _TestRegistry(repo_root=repo_root, modules=modules)
    for mod in sorted(modules):
        if (repo_root / mod / "build.zig").is_file():
            mod_name = Path(mod).name
            tgt = f"{mod_name}_zig_library"
            reg.ensure_test(tgt, f"{mod_name}_zig_tests")
            reg.test_targets[tgt].modules.add(mod)
            reg.module_to_tests.setdefault(mod, set()).add(tgt)
    test_roots = (
        repo_root / "tests",
        repo_root / "libs",
    )
    for auto_root in test_roots:
        if not auto_root.is_dir():
            continue
        for zfile in sorted(auto_root.rglob("*.zig")):
            if _SKIP_DIR_PARTS.intersection(zfile.parts) or not _is_within_root(
                zfile, repo_root.resolve()
            ):
                continue
            name = zfile.stem
            rel_z = zfile.relative_to(repo_root).as_posix()
            if auto_root.name != "tests" and "/tests/" not in rel_z:
                continue
            if rel_z.startswith(
                (
                    "tests/mocks/",
                    "tests/support/",
                    "tests/fixtures/",
                    "tests/zig_host/",
                    "tests/bench/",
                    "tests/golden/",
                )
            ):
                continue
            if name in {"build", "root", "mocks", "helpers"} or name.endswith(
                ("_helper", "_harness", "_api", "_types", "_fake", "_stub")
            ):
                continue
            is_test_dir = (
                "/tests/" in rel_z
                or rel_z.startswith("tests/zig_build_graph/")
                or (auto_root.name == "tests" and "/" not in rel_z[len("tests/") :])
            )
            if not (is_test_dir or name.startswith(("test_", "fuzz_"))):
                continue
            reg.ensure_test(name, name)
            reg.register_zig_source(name, rel_z)
    if (repo_root / "libs/boards/ra8_board_ra8p1").is_dir():
        reg.ensure_test("ra8_board_ra8p1_prefixed_zig_library", "test_ra8_board_ra8p1_cov")
        reg.module_to_tests.setdefault("libs/boards/ra8_board_ra8p1", set()).update(
            {
                "ra8_board_ra8p1_prefixed_zig_library",
                "test_ra8_board_ra8p1_cov",
                "test_ra8_npu",
                "test_ra8_npu_loader",
            }
        )
        reg.ensure_test("test_ra8_npu", "test_ra8_npu")
        reg.ensure_test("test_ra8_npu_loader", "test_ra8_npu_loader")
    return reg


def build_repo_graph(repo_root: Path) -> RepoGraph:
    """Build the complete module, example, and host-test dependency graph."""
    modules = _collect_modules(repo_root)
    module_rdeps: dict[str, set[str]] = {}
    for mod_rel in sorted(modules):
        for dep_mod in _collect_module_deps(repo_root, mod_rel, modules):
            module_rdeps.setdefault(dep_mod, set()).add(mod_rel)
    examples_by_dir: dict[str, ExampleSpec] = {}
    examples_by_name: dict[str, ExampleSpec] = {}
    ex_root = repo_root / "examples"
    if ex_root.is_dir():
        for zon_file in sorted(ex_root.rglob("app.zon")):
            if "build" in zon_file.parts or "_unsupported" in zon_file.parts:
                continue
            spec = _parse_single_example(repo_root, zon_file, modules)
            examples_by_dir[spec.rel_dir] = spec
            examples_by_name[spec.name] = spec
    reg = _collect_test_targets(repo_root, modules)
    return RepoGraph(
        repo_root=repo_root,
        modules=modules,
        module_rdeps=module_rdeps,
        examples_by_dir=examples_by_dir,
        examples_by_name=examples_by_name,
        smoke_apps=_parse_smoke_apps(repo_root),
        test_targets=reg.test_targets,
        source_to_tests=reg.source_to_tests,
        module_to_tests=reg.module_to_tests,
    )
