# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Repository build and dependency graph parser for CI target selection."""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path

UNIVERSAL_APP_MODULES: tuple[str, ...] = (
    "libs/ra8_core",
    "libs/ra8_hal",
    "libs/ra8_usb_pal",
    "libs/ra8_net_pal",
    "libs/ra8_secure_app",
    "libs/ra8_nsc",
    "libs/if",
    "libs/if_ra8_cgc",
    "libs/if_ra8_gpt",
)

RA8_ADD_APP_KEYWORDS: frozenset[str] = frozenset(
    {
        "AUX_SRCS",
        "BOARD",
        "BOOT_PROFILE",
        "CPU1_IMAGE",
        "DESCRIPTION",
        "EXTRA_SRCS",
        "LIBS",
        "MRAM_LENGTH",
        "NAME",
        "NO_NSC",
        "NSC_SRCS",
        "NS_INLINE_IMAGE",
        "OFF_TARGET_LIBS",
        "SRAM_TEXT",
        "STACK_BYTES",
        "THREADX_HEAP",
        "USES",
    }
)

_MIN_TWO_ARGS = 2
_MIN_THREE_ARGS = 3
_INCLUDE_RE = re.compile(r'#\s*include\s*[<"]([^>"]+)[>"]')
_ZON_PATH_RE = re.compile(r'\.path\s*=\s*"([^"]+)"')
_CMAKE_LIB_REF_RE = re.compile(r"\blibs/([A-Za-z0-9_]+)\b")
_PROJECT_RE = re.compile(r"\bproject\s*\(\s*([A-Za-z0-9_]+)")


@dataclass
class ExampleSpec:
    """Metadata parsed from an example's CMakeLists.txt."""

    name: str
    board: str
    rel_dir: str
    libs: set[str] = field(default_factory=set)
    extra_srcs: set[str] = field(default_factory=set)


@dataclass
class TestTargetSpec:
    """Host test target and its CTest case names."""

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
    """Mutable accumulator used while parsing CMake test definitions."""

    repo_root: Path
    modules: set[str]
    header_to_modules: dict[str, set[str]]
    aux_headers: dict[str, list[Path]]
    test_targets: dict[str, TestTargetSpec] = field(default_factory=dict)
    source_to_tests: dict[str, set[str]] = field(default_factory=dict)
    module_to_tests: dict[str, set[str]] = field(default_factory=dict)
    removed_sources: set[str] = field(default_factory=set)

    def ensure_ctest(self, target_name: str, ctest_name: str) -> None:
        """Ensure ``target_name`` exists and tracks ``ctest_name``."""
        spec = self.test_targets.setdefault(target_name, TestTargetSpec(cmake_target=target_name))
        spec.ctest_names.add(ctest_name)

    def register_source(self, target_name: str, rel_src: str) -> None:
        """Associate ``rel_src`` and its transitive header modules with ``target_name``."""
        spec = self.test_targets.setdefault(target_name, TestTargetSpec(cmake_target=target_name))
        spec.source_paths.add(rel_src)
        self.source_to_tests.setdefault(rel_src, set()).add(target_name)
        src_abs = self.repo_root / rel_src
        if not src_abs.is_file():
            return
        pending = parse_includes(src_abs)
        seen_hdrs: set[str] = set()
        while pending:
            hdr_name = pending.pop()
            if hdr_name in seen_hdrs:
                continue
            seen_hdrs.add(hdr_name)
            for mod in self.header_to_modules.get(hdr_name, ()):
                spec.modules.add(mod)
                self.module_to_tests.setdefault(mod, set()).add(target_name)
            for aux_hdr in self.aux_headers.get(hdr_name, ()):
                pending.extend(parse_includes(aux_hdr))


def strip_cmake_comments(text: str) -> str:
    """Remove CMake ``#`` comments outside double-quoted strings."""
    out: list[str] = []
    in_quotes = False
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch == '"' and (i == 0 or text[i - 1] != "\\"):
            in_quotes = not in_quotes
            out.append(ch)
        elif ch == "#" and not in_quotes:
            while i < n and text[i] != "\n":
                i += 1
            continue
        else:
            out.append(ch)
        i += 1
    return "".join(out)


def extract_cmake_call_tokens(clean_text: str, func_name: str) -> list[list[str]]:
    """Return tokenized argument lists for every ``func_name(...)`` invocation."""
    pattern = re.compile(rf"\b{re.escape(func_name)}\s*\(")
    calls: list[list[str]] = []
    for match in pattern.finditer(clean_text):
        pos = match.end()
        depth = 1
        in_quotes = False
        start = pos
        while pos < len(clean_text) and depth > 0:
            ch = clean_text[pos]
            if ch == '"' and clean_text[pos - 1] != "\\":
                in_quotes = not in_quotes
            elif not in_quotes:
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
            pos += 1
        if depth == 0:
            body = clean_text[start : pos - 1]
            calls.append([tok.strip('"') for tok in re.findall(r'"[^"]*"|\S+', body)])
    return calls


def resolve_module_name(modules: set[str], name: str) -> str | None:
    """Resolve a library short name to its repo-relative module directory."""
    for prefix in ("libs/", "apps/shared_libs/"):
        candidate = f"{prefix}{name}"
        if candidate in modules:
            return candidate
    return None


def parse_includes(path: Path) -> list[str]:
    """Return header basenames included by a C/C++ file."""
    text = path.read_text(encoding="utf-8", errors="replace")
    return [Path(inc).name for inc in _INCLUDE_RE.findall(text)]


def _collect_modules(repo_root: Path) -> tuple[set[str], dict[str, set[str]], dict[str, set[str]]]:
    """Discover modules and index headers per module."""
    modules: set[str] = set()
    header_to_modules: dict[str, set[str]] = {}
    own_headers: dict[str, set[str]] = {}
    for parent in ("libs", "apps/shared_libs"):
        base = repo_root / parent
        if not base.is_dir():
            continue
        for child in sorted(base.iterdir()):
            if not child.is_dir() or child.name in {"third_party", "README.md"}:
                continue
            rel = child.relative_to(repo_root).as_posix()
            modules.add(rel)
            mod_hdrs: set[str] = set()
            for sub in ("inc", "src"):
                sub_dir = child / sub
                if sub_dir.is_dir():
                    for hdr in sub_dir.rglob("*.h"):
                        mod_hdrs.add(hdr.name)
                        header_to_modules.setdefault(hdr.name, set()).add(rel)
            own_headers[rel] = mod_hdrs
    return modules, header_to_modules, own_headers


def _collect_mod_header_deps(
    mod_dir: Path,
    mod: str,
    header_to_modules: dict[str, set[str]],
    own_mod_hdrs: set[str],
) -> set[str]:
    """Collect module dependencies inferred from C/C++ ``#include`` directives."""
    found: set[str] = set()
    for ext in ("*.h", "*.c", "*.cpp", "*.cc"):
        for src_file in mod_dir.rglob(ext):
            rel_parts = src_file.relative_to(mod_dir).parts
            if "tests" in rel_parts or "build" in rel_parts:
                continue
            for hdr_name in parse_includes(src_file):
                if hdr_name in own_mod_hdrs:
                    continue
                for target_mod in header_to_modules.get(hdr_name, ()):
                    if target_mod != mod:
                        found.add(target_mod)
    return found


def _collect_mod_deps(
    repo_root: Path,
    mod: str,
    modules: set[str],
    header_to_modules: dict[str, set[str]],
    own_headers: dict[str, set[str]],
) -> set[str]:
    """Collect direct module dependencies for a single module."""
    found: set[str] = set()
    mod_dir = repo_root / mod
    zon_path = mod_dir / "build.zig.zon"
    if zon_path.is_file():
        for rel_dep in _ZON_PATH_RE.findall(zon_path.read_text(encoding="utf-8", errors="replace")):
            try:
                dep_rel = (mod_dir / rel_dep).resolve().relative_to(repo_root.resolve()).as_posix()
            except ValueError:
                continue
            if dep_rel in modules and dep_rel != mod:
                found.add(dep_rel)
    cmake_path = mod_dir / "CMakeLists.txt"
    if cmake_path.is_file():
        cmake_clean = strip_cmake_comments(cmake_path.read_text(encoding="utf-8", errors="replace"))
        for lib_ref in _CMAKE_LIB_REF_RE.findall(cmake_clean):
            target_mod = resolve_module_name(modules, lib_ref)
            if target_mod and target_mod != mod:
                found.add(target_mod)
    found.update(
        _collect_mod_header_deps(mod_dir, mod, header_to_modules, own_headers.get(mod, set()))
    )
    return found


def _build_module_rdeps(
    repo_root: Path,
    modules: set[str],
    header_to_modules: dict[str, set[str]],
    own_headers: dict[str, set[str]],
) -> dict[str, set[str]]:
    """Build direct reverse-dependency map between modules."""
    rdeps: dict[str, set[str]] = {m: set() for m in modules}
    for mod in sorted(modules):
        for dst_mod in _collect_mod_deps(repo_root, mod, modules, header_to_modules, own_headers):
            rdeps[dst_mod].add(mod)
    return rdeps


def _expand_transitive_app_libs(libs: set[str], modules: set[str]) -> set[str]:
    """Add transitive library dependencies imposed by cmake/ra8_app/sources.cmake."""
    expanded = set(libs)
    rules: tuple[tuple[tuple[str, ...], tuple[str, ...]], ...] = (
        (("apps/shared_libs/comic",), ("unarch",)),
        (("apps/shared_libs/epub",), ("xml",)),
        (
            ("apps/shared_libs/reflow", "apps/shared_libs/rabook_compile"),
            ("ra8_jpeg", "ra8_gfx", "ra8_imgdec", "ra8_mem"),
        ),
        (("libs/ra8_camera", "libs/ra8_io_bus"), ("ra8_io", "ra8_jpeg")),
    )
    for triggers, extras in rules:
        if any(t in expanded for t in triggers):
            for extra_name in extras:
                extra_mod = resolve_module_name(modules, extra_name)
                if extra_mod:
                    expanded.add(extra_mod)
    return expanded


def _parse_ra8_add_app_example(
    repo_root: Path,
    cmake_file: Path,
    rel_dir: str,
    toks: list[str],
    modules: set[str],
) -> ExampleSpec:
    """Build an ExampleSpec from tokenized ``ra8_add_app(...)`` arguments."""
    name = cmake_file.parent.name
    board = "ek-ra8d2"
    libs: set[str] = set()
    extra_srcs: set[str] = set()
    cur: str | None = None
    got_name = False
    for tok in toks:
        if tok in RA8_ADD_APP_KEYWORDS:
            cur = tok
        elif cur == "NAME" and not got_name:
            name, got_name = tok, True
        elif cur == "BOARD":
            board = tok.replace("_", "-")
        elif cur in {"LIBS", "OFF_TARGET_LIBS"}:
            resolved = resolve_module_name(modules, tok)
            if resolved:
                libs.add(resolved)
        elif cur == "EXTRA_SRCS":
            norm = tok.replace("${_d}/", "").replace("${CMAKE_CURRENT_SOURCE_DIR}/", "")
            if norm.startswith("/"):
                continue
            cand = repo_root / norm if (repo_root / norm).exists() else cmake_file.parent / norm
            try:
                extra_srcs.add(cand.resolve().relative_to(repo_root.resolve()).as_posix())
            except ValueError:
                extra_srcs.add(norm.lstrip("./"))
    for univ in UNIVERSAL_APP_MODULES:
        if univ in modules:
            libs.add(univ)
    board_mod = f"libs/ra8_board_{board.replace('-', '_')}"
    if board_mod in modules:
        libs.add(board_mod)
    return ExampleSpec(
        name=name,
        board=board,
        rel_dir=rel_dir,
        libs=_expand_transitive_app_libs(libs, modules),
        extra_srcs=extra_srcs,
    )


def _parse_single_example(
    repo_root: Path,
    cmake_file: Path,
    modules: set[str],
    header_to_modules: dict[str, set[str]],
) -> ExampleSpec | None:
    """Parse one example CMakeLists.txt into an ExampleSpec."""
    rel_dir = cmake_file.parent.relative_to(repo_root).as_posix()
    if "/_unsupported/" in f"/{rel_dir}/":
        return None
    clean = strip_cmake_comments(cmake_file.read_text(encoding="utf-8", errors="replace"))
    calls = extract_cmake_call_tokens(clean, "ra8_add_app")
    if calls:
        return _parse_ra8_add_app_example(repo_root, cmake_file, rel_dir, calls[0], modules)

    board_dir = cmake_file.relative_to(repo_root).parts[1]
    proj_m = _PROJECT_RE.search(clean)
    name = proj_m.group(1) if proj_m else cmake_file.parent.name
    libs: set[str] = set()
    for lib_ref in _CMAKE_LIB_REF_RE.findall(clean):
        resolved = resolve_module_name(modules, lib_ref)
        if resolved:
            libs.add(resolved)
    src_dir = cmake_file.parent / "src"
    if src_dir.is_dir():
        for c_file in src_dir.rglob("*.c"):
            for hdr_name in parse_includes(c_file):
                libs.update(header_to_modules.get(hdr_name, ()))
    return ExampleSpec(name=name, board=board_dir.replace("_", "-"), rel_dir=rel_dir, libs=libs)


def _parse_smoke_apps(repo_root: Path) -> dict[str, list[str]]:
    """Parse runnable EIL smoke app lists from scripts/emu/smoke.sh."""
    smoke_path = repo_root / "scripts/emu/smoke.sh"
    result: dict[str, list[str]] = {
        "ek-ra8d2": ["blink"],
        "fpb-ra8e1": ["blink_fpb_ra8e1"],
        "fpb-ra4t1": ["blink_fpb_ra4t1"],
    }
    if not smoke_path.is_file():
        return result
    text = smoke_path.read_text(encoding="utf-8", errors="replace")
    m_ek = re.search(r'if \[ "\$\{#apps\[@\]\}" -eq 0 \]; then\s+apps=\((.*?)\)', text, re.DOTALL)
    if m_ek and m_ek.group(1).split():
        result["ek-ra8d2"] = m_ek.group(1).split()
    for target in ("fpb-ra8e1", "fpb-ra4t1"):
        m_single = re.search(
            rf'smoke_run_single_target\s+"{re.escape(target)}"\s+"[^:"]+::([A-Za-z0-9_]+)"',
            text,
        )
        if m_single:
            result[target] = [m_single.group(1)]
    return result


def _normalize_cmake_test_path(path_expr: str, repo_root: Path) -> str | None:
    """Resolve a CMake ${FW_ROOT}/... or ${CMAKE_CURRENT_SOURCE_DIR}/... path."""
    cleaned = path_expr.strip().strip('"')
    if "${FW_ROOT}/" in cleaned:
        cleaned = cleaned.split("${FW_ROOT}/", 1)[1]
    elif "${CMAKE_CURRENT_SOURCE_DIR}/" in cleaned:
        suffix = cleaned.split("${CMAKE_CURRENT_SOURCE_DIR}/", 1)[1]
        cleaned = suffix[3:] if suffix.startswith("../") else f"tests/{suffix}"
    else:
        return None
    try:
        return (repo_root / cleaned).resolve().relative_to(repo_root.resolve()).as_posix()
    except ValueError:
        return cleaned


def _parse_zig_library_call(toks: list[str], repo_root: Path) -> tuple[str, str]:
    """Extract ``(NAME, ZIG_ROOT)`` from ``ra8_add_zig_library(...)`` tokens."""
    zig_name, zig_root, cur = "", "", ""
    for tok in toks:
        if tok in {"NAME", "ZIG_ROOT", "LIBRARY_NAME", "DEPENDS"}:
            cur = tok
        elif cur == "NAME" and not zig_name:
            zig_name, cur = tok, ""
        elif cur == "ZIG_ROOT" and not zig_root:
            zig_root, cur = _normalize_cmake_test_path(tok, repo_root) or "", ""
    return zig_name, zig_root


def _register_special_test_suites(reg: _TestRegistry) -> None:
    """Register special non-globbed test suites (exfat, alphabet_soup, ra8p1, ABI fixtures)."""
    if (reg.repo_root / "tests/host/src/exfat_fs_test.c").is_file():
        reg.ensure_ctest("test_ra8_fs_exfat", "test_ra8_fs_exfat")
        reg.register_source("test_ra8_fs_exfat", "tests/host/src/exfat_fs_test.c")
    if (reg.repo_root / "apps/host/alphabet_soup").is_dir():
        reg.ensure_ctest("test_alphabet_soup", "test_alphabet_soup_cli_.*")
        for c_src in (reg.repo_root / "apps/host/alphabet_soup").rglob("*.c"):
            reg.register_source("test_alphabet_soup", c_src.relative_to(reg.repo_root).as_posix())
    if (reg.repo_root / "libs/ra8_board_ra8p1").is_dir():
        reg.ensure_ctest("ra8_board_ra8p1_prefixed_zig_library", "test_ra8_board_ra8p1_cov")
        reg.module_to_tests.setdefault("libs/ra8_board_ra8p1", set()).update(
            {
                "ra8_board_ra8p1_prefixed_zig_library",
                "test_ra8_board_ra8p1_cov",
                "test_ra8_npu",
                "test_ra8_npu_loader",
            }
        )
        reg.ensure_ctest("test_ra8_npu", "test_ra8_npu")
        reg.ensure_ctest("test_ra8_npu_loader", "test_ra8_npu_loader")
    fixture_specs = (
        (
            "tests/zig_abi_fixture",
            ("ra8_abi_fixture_c_consumer", "ra8_abi_fixture_rust_consumer"),
            (
                "ra8_abi_fixture_c_consumer",
                "ra8_abi_fixture_rust_consumer",
                "ra8_abi_fixture_negative_layout",
                "ra8_abi_fixture_negative_missing_symbol",
            ),
        ),
        (
            "tests/rust_abi_fixture",
            (
                "ra8_rust_abi_fixture_library",
                "ra8_rust_abi_fixture_c_consumer",
                "ra8_rust_abi_fixture_zig_consumer",
            ),
            (
                "ra8_rust_abi_fixture_c_consumer",
                "ra8_rust_abi_fixture_native",
                "ra8_rust_abi_fixture_zig_consumer",
                "ra8_rust_abi_fixture_symbols",
            ),
        ),
        (
            "tests/abi_chain_fixture",
            ("ra8_abi_chain_library", "ra8_abi_chain_c_consumer"),
            ("ra8_abi_chain_c_consumer",),
        ),
    )
    for fixture_dir, targets, ctests in fixture_specs:
        if (reg.repo_root / fixture_dir).is_dir():
            for tgt in targets:
                spec = reg.test_targets.setdefault(tgt, TestTargetSpec(cmake_target=tgt))
                spec.ctest_names.update(ctests)


def _ingest_zig_and_removals(cmake_file: Path, clean: str, reg: _TestRegistry) -> None:
    """Extract Zig test registrations and RA8_TEST_SOURCES removals into ``reg``."""
    for toks in extract_cmake_call_tokens(clean, "ra8_add_zig_library"):
        zig_name, zig_root = _parse_zig_library_call(toks, reg.repo_root)
        if zig_name and zig_root:
            cmake_target = f"{zig_name}_zig_library"
            reg.ensure_ctest(cmake_target, f"{zig_name}_zig_tests")
            if zig_root in reg.modules:
                reg.test_targets[cmake_target].modules.add(zig_root)
                reg.module_to_tests.setdefault(zig_root, set()).add(cmake_target)
    if cmake_file.name != "unit_tests.cmake":
        return
    for toks in extract_cmake_call_tokens(clean, "list"):
        if (
            len(toks) >= _MIN_THREE_ARGS
            and toks[0] == "REMOVE_ITEM"
            and toks[1] == "RA8_TEST_SOURCES"
        ):
            for item in toks[2:]:
                norm = _normalize_cmake_test_path(item, reg.repo_root)
                if norm:
                    reg.removed_sources.add(norm)


def _ingest_ra8_test_sources(clean: str, reg: _TestRegistry) -> None:
    """Extract ``ra8_test_add_sources`` calls into ``reg``."""
    for toks in extract_cmake_call_tokens(clean, "ra8_test_add_sources"):
        if len(toks) >= _MIN_TWO_ARGS and not toks[0].startswith("${"):
            for src_tok in toks[1:]:
                if norm := _normalize_cmake_test_path(src_tok, reg.repo_root):
                    reg.register_source(toks[0], norm)
    _ingest_ra8_test_sources(clean, reg)


def _ingest_c_targets(clean: str, reg: _TestRegistry) -> None:
    """Extract ``ra8_add_test``, ``add_executable``, and ``target_sources`` into ``reg``."""
    for toks in extract_cmake_call_tokens(clean, "ra8_add_test"):
        if len(toks) >= _MIN_TWO_ARGS:
            reg.ensure_ctest(toks[0], toks[0])
            if norm := _normalize_cmake_test_path(toks[1], reg.repo_root):
                reg.register_source(toks[0], norm)
    for toks in extract_cmake_call_tokens(clean, "add_executable"):
        if (
            len(toks) >= _MIN_TWO_ARGS
            and not toks[0].startswith("${")
            and toks[0] != "test_reflow_v2"
        ):
            reg.ensure_ctest(toks[0], toks[0])
            for src_tok in toks[1:]:
                if norm := _normalize_cmake_test_path(src_tok, reg.repo_root):
                    reg.register_source(toks[0], norm)
    for toks in extract_cmake_call_tokens(clean, "target_sources"):
        if (
            len(toks) >= _MIN_THREE_ARGS
            and not toks[0].startswith("${")
            and toks[0] != "test_reflow_v2"
        ):
            for src_tok in toks[1:]:
                if src_tok not in {"PRIVATE", "PUBLIC", "INTERFACE"} and (
                    norm := _normalize_cmake_test_path(src_tok, reg.repo_root)
                ):
                    reg.register_source(toks[0], norm)


def _index_aux_headers(repo_root: Path) -> dict[str, list[Path]]:
    """Index headers under examples/ and apps/board/ for transitive test #includes."""
    aux_hdrs: dict[str, list[Path]] = {}
    for parent in ("examples", "apps/board"):
        root = repo_root / parent
        if not root.is_dir():
            continue
        for hdr in root.rglob("*.h"):
            if "build" not in hdr.relative_to(root).parts:
                aux_hdrs.setdefault(hdr.name, []).append(hdr)
    return aux_hdrs


def _parse_tests_graph(
    repo_root: Path,
    modules: set[str],
    header_to_modules: dict[str, set[str]],
) -> _TestRegistry:
    """Parse CTest and CMake host test targets and map them to files and modules."""
    reg = _TestRegistry(
        repo_root=repo_root,
        modules=modules,
        header_to_modules=header_to_modules,
        aux_headers=_index_aux_headers(repo_root),
        module_to_tests={m: set() for m in modules},
    )
    cmake_dir = repo_root / "tests/cmake"
    if cmake_dir.is_dir():
        for cmake_file in sorted(cmake_dir.glob("*.cmake")):
            clean = strip_cmake_comments(cmake_file.read_text(encoding="utf-8", errors="replace"))
            _ingest_zig_and_removals(cmake_file, clean, reg)
            _ingest_c_targets(clean, reg)
    auto_globs = [
        *(repo_root / "tests").glob("*/src/test_*.c"),
        *(repo_root / "apps/board/stand_alone").glob("*/tests/src/test_*.c"),
        *(repo_root / "apps/shared_libs").glob("*/tests/src/test_*.c"),
    ]
    for src_abs in sorted(auto_globs):
        rel = src_abs.relative_to(repo_root).as_posix()
        if rel not in reg.removed_sources:
            reg.ensure_ctest(src_abs.stem, src_abs.stem)
            reg.register_source(src_abs.stem, rel)
    _register_special_test_suites(reg)
    return reg


def build_repo_graph(repo_root: Path) -> RepoGraph:
    """Parse all dependency sources under ``repo_root`` into a ``RepoGraph``."""
    modules, header_to_modules, own_headers = _collect_modules(repo_root)
    module_rdeps = _build_module_rdeps(repo_root, modules, header_to_modules, own_headers)
    examples_by_dir: dict[str, ExampleSpec] = {}
    examples_by_name: dict[str, ExampleSpec] = {}
    ex_root = repo_root / "examples"
    if ex_root.is_dir():
        for cmake_file in sorted(ex_root.rglob("CMakeLists.txt")):
            spec = _parse_single_example(repo_root, cmake_file, modules, header_to_modules)
            if spec is not None:
                examples_by_dir[spec.rel_dir] = spec
                examples_by_name[spec.name] = spec
    reg = _parse_tests_graph(repo_root, modules, header_to_modules)
    return RepoGraph(
        repo_root=repo_root,
        modules=modules,
        header_to_modules=header_to_modules,
        module_rdeps=module_rdeps,
        examples_by_dir=examples_by_dir,
        examples_by_name=examples_by_name,
        smoke_apps=_parse_smoke_apps(repo_root),
        test_targets=reg.test_targets,
        source_to_tests=reg.source_to_tests,
        module_to_tests=reg.module_to_tests,
    )
