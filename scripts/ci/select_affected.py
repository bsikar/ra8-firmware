#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Dependency-aware PR CI target planner for ra8-firmware.

Classifies a git diff or explicit changed-file list against the parsed
repository dependency graph into ``skip``, ``scoped``, or ``full`` plans for
host unit tests and per-board EIL smoke runs.
"""

from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from dep_graph import ExampleSpec, RepoGraph, build_repo_graph, resolve_module_name

BOARD_BLINK_APP: dict[str, str] = {
    "ek-ra8d2": "blink",
    "fpb-ra8e1": "blink_fpb_ra8e1",
    "fpb-ra4t1": "blink_fpb_ra4t1",
}
BOARD_JSON_KEYS: tuple[tuple[str, str, str], ...] = (
    ("ek-ra8d2", "ek_ra8d2", "eil_ek_ra8d2"),
    ("fpb-ra8e1", "fpb_ra8e1", "eil_fpb_ra8e1"),
    ("fpb-ra4t1", "fpb_ra4t1", "eil_fpb_ra4t1"),
)
FULL_EXACT_PATHS: frozenset[str] = frozenset(
    {
        ".zig-host-target.json",
        ".zig-test-contract.json",
        "VERSION",
        "build.zig",
        "build.zig.zon",
        "ci/ci-config.json",
        "justfile",
        "pyproject.toml",
        "uv.lock",
    }
)
FULL_PREFIXES: tuple[str, ...] = (
    ".github/workflows/",
    "libs/core/fw_arch_armv8m/",
    "config/",
    "just/",
    "libs/core/ra8_posix/",
    "scripts/builders/",
    "scripts/ci/",
    "scripts/emu/",
    "tools/host_ar/",
    "build/",
)
SHARED_TEST_HARNESS_PREFIXES: tuple[str, ...] = (
    "tests/build.zig",
    "tests/build.zig.zon",
    "tests/zig_host/",
    "tests/fixtures/",
    "tests/mocks/",
    "tests/zig_build_graph/",
    "tests/support/",
)
SKIP_EXACT_PATHS: frozenset[str] = frozenset(
    {
        "CHANGELOG.md",
        "LICENSE.txt",
        "THIRD_PARTY_LICENSES.md",
    }
)
SKIP_PREFIXES: tuple[str, ...] = ("docs/",)
FIXTURE_TEST_PREFIXES: tuple[tuple[str, tuple[str, ...]], ...] = ()

MAX_SCOPED_TESTS = 90
MAX_TEST_REGEX_LEN = 4096
_LIBS_PART_LEN = 2
_SHARED_LIBS_PART_LEN = 3


def _closure(graph: RepoGraph, seed_modules: set[str]) -> set[str]:
    """Return transitive reverse-dependency closure for ``seed_modules``."""
    visited = set(seed_modules)
    queue = sorted(seed_modules)
    while queue:
        cur = queue.pop(0)
        for dep in sorted(graph.module_rdeps.get(cur, ())):
            if dep not in visited:
                visited.add(dep)
                queue.append(dep)
    return visited


def _is_skip_path(path: str) -> bool:
    """Return True if ``path`` is documentation or non-code metadata."""
    return path in SKIP_EXACT_PATHS or path.startswith(SKIP_PREFIXES) or path.endswith(".md")


def _is_full_path(path: str) -> bool:
    """Return True if ``path`` requires a conservative full CI run."""
    return path in FULL_EXACT_PATHS or path.startswith(FULL_PREFIXES)


def _find_owning_module(path: str, modules: set[str]) -> str | None:
    """Return the module directory containing ``path``, if any."""
    parts = Path(path).parts
    if len(parts) >= _SHARED_LIBS_PART_LEN and parts[0] == "libs":
        cand = f"libs/{parts[1]}/{parts[2]}"
        if cand in modules:
            return cand
    if len(parts) >= _LIBS_PART_LEN and parts[0] == "libs":
        cand = f"libs/{parts[1]}"
        return cand if cand in modules else None
    return None


def _find_owning_example(path: str, examples_by_dir: dict[str, ExampleSpec]) -> ExampleSpec | None:
    """Return the ExampleSpec whose directory contains ``path``, if any."""
    for rel_dir, spec in examples_by_dir.items():
        if path == rel_dir or path.startswith(f"{rel_dir}/"):
            return spec
    return None


def _map_third_party_shared_lib(path: str, modules: set[str]) -> set[str] | None:
    """Map edits under pure-Zig codec/archive libraries to owning modules."""
    if path.startswith("libs/codecs/fw_deflate/"):
        mod = resolve_module_name("fw_epub", modules)
        return {mod} if mod else set()
    if path.startswith(("libs/codecs/fw_imgdec/", "libs/codecs/fw_ttf/")):
        names = ("fw_reflow", "fw_rabook_compile")
        return {m for n in names if (m := resolve_module_name(n, modules))}
    return None


def _format_test_regex(test_names: set[str]) -> str:
    """Build an anchored exact-match host test regex."""
    if not test_names:
        return ""
    parts = [
        f"{re.escape(name[:-2])}.*" if name.endswith(".*") else re.escape(name)
        for name in sorted(test_names)
    ]
    return f"^({'|'.join(parts)})$"


def _full_plan() -> dict[str, object]:
    """Return the conservative full CI plan."""
    return {
        "mode": "full",
        "run_host_tests": True,
        "host_targets": [],
        "test_regex": "",
        "eil_ek_ra8d2": {"run": True, "mode": "full", "apps": []},
        "eil_fpb_ra8e1": {"run": True, "mode": "full", "apps": []},
        "eil_fpb_ra4t1": {"run": True, "mode": "full", "apps": []},
    }


def _skip_plan() -> dict[str, object]:
    """Return the docs/non-code skip CI plan."""
    return {
        "mode": "skip",
        "run_host_tests": False,
        "host_targets": [],
        "test_regex": "",
        "eil_ek_ra8d2": {"run": False, "mode": "skip", "apps": []},
        "eil_fpb_ra8e1": {"run": False, "mode": "skip", "apps": []},
        "eil_fpb_ra4t1": {"run": False, "mode": "skip", "apps": []},
    }


def _classify_single_path(
    graph: RepoGraph,
    path: str,
    seed_modules: set[str],
    direct_tests: set[str],
    direct_examples: set[str],
) -> tuple[bool, bool]:
    """Classify one non-skip path, returning ``(matched, full_host_tests)``."""
    matched, full_host = False, False
    if (mod := _find_owning_module(path, graph.modules)) is not None:
        seed_modules.add(mod)
        matched = True
    if (tp_mods := _map_third_party_shared_lib(path, graph.modules)) is not None:
        seed_modules.update(tp_mods)
        matched = True
    if (ex := _find_owning_example(path, graph.examples_by_dir)) is not None:
        direct_examples.add(ex.name)
        matched = True
    for spec in graph.examples_by_dir.values():
        if path in spec.extra_srcs:
            direct_examples.add(spec.name)
            matched = True
    if path in graph.source_to_tests:
        direct_tests.update(graph.source_to_tests[path])
        matched = True
    for prefix, targets in FIXTURE_TEST_PREFIXES:
        if path.startswith(prefix):
            direct_tests.update(targets)
            matched = True
    if path.startswith(SHARED_TEST_HARNESS_PREFIXES):
        full_host = matched = True
    if path.startswith("tools/mkbookimg/"):
        if "test_ra8_mkbookimg_names" in graph.test_targets:
            direct_tests.add("test_ra8_mkbookimg_names")
        else:
            full_host = True
        matched = True
    return matched, full_host


def _classify_changed_paths(
    graph: RepoGraph,
    changed_files: list[str],
) -> tuple[bool, bool, set[str], set[str], set[str]]:
    """Classify changed paths into modules, direct test targets, and examples."""
    full_host_tests = False
    seed_modules: set[str] = set()
    direct_tests: set[str] = set()
    direct_examples: set[str] = set()
    for raw_path in changed_files:
        path = Path(raw_path).as_posix().lstrip("./")
        if not path or _is_skip_path(path):
            continue
        if _is_full_path(path):
            return True, True, set(), set(), set()
        matched, path_full_host = _classify_single_path(
            graph, path, seed_modules, direct_tests, direct_examples
        )
        full_host_tests = full_host_tests or path_full_host
        if not matched:
            return True, True, set(), set(), set()
    return False, full_host_tests, seed_modules, direct_tests, direct_examples


def _build_host_test_plan(
    graph: RepoGraph,
    affected_modules: set[str],
    direct_tests: set[str],
    *,
    full_host_tests: bool,
) -> tuple[bool, list[str], str]:
    """Compute ``(run_host_tests, host_targets, test_regex)``."""
    selected_targets: set[str] = set(direct_tests)
    for mod in affected_modules:
        selected_targets.update(graph.module_to_tests.get(mod, ()))
    selected_targets.discard("test_coverage_compile_all")
    selected_tests: set[str] = set()
    for tgt in selected_targets:
        spec = graph.test_targets.get(tgt)
        selected_tests.update(spec.test_names if spec else {tgt})
    test_regex = _format_test_regex(selected_tests)
    if full_host_tests or (
        len(selected_tests) > MAX_SCOPED_TESTS or len(test_regex) > MAX_TEST_REGEX_LEN
    ):
        return True, [], ""
    if selected_targets and selected_tests:
        return True, sorted(selected_targets), test_regex
    return False, [], ""


def _build_eil_board_plans(
    graph: RepoGraph,
    non_skip: list[str],
    affected_modules: set[str],
    direct_examples: set[str],
) -> dict[str, dict[str, object]]:
    """Compute per-board EIL smoke plans."""
    affected_by_board: dict[str, set[str]] = {
        "ek-ra8d2": set(),
        "fpb-ra8e1": set(),
        "fpb-ra4t1": set(),
    }
    for ex_name in direct_examples:
        ex_spec = graph.examples_by_name.get(ex_name)
        if ex_spec and ex_spec.board in affected_by_board:
            affected_by_board[ex_spec.board].add(ex_name)
    for ex_spec in graph.examples_by_dir.values():
        if ex_spec.board in affected_by_board and (ex_spec.libs & affected_modules):
            affected_by_board[ex_spec.board].add(ex_spec.name)
    board_plans: dict[str, dict[str, object]] = {}
    for board_dash, board_snake, json_key in BOARD_JSON_KEYS:
        smoke_list = graph.smoke_apps.get(board_dash, [BOARD_BLINK_APP[board_dash]])
        board_affected = affected_by_board[board_dash]
        board_touched = (
            bool(board_affected)
            or f"libs/boards/ra8_board_{board_snake}" in affected_modules
            or any(
                Path(p).as_posix().lstrip("./").startswith(f"examples/{board_snake}/")
                for p in non_skip
            )
        )
        if not board_touched:
            board_plans[json_key] = {"run": False, "mode": "skip", "apps": []}
            continue
        affected_smoke = [app for app in smoke_list if app in board_affected]
        if len(smoke_list) > 1 and len(affected_smoke) >= len(smoke_list):
            board_plans[json_key] = {"run": True, "mode": "full", "apps": []}
            continue
        apps: list[str] = [BOARD_BLINK_APP[board_dash]]
        for app in affected_smoke:
            if app not in apps:
                apps.append(app)
        board_plans[json_key] = {"run": True, "mode": "scoped", "apps": apps}
    return board_plans


def plan_affected(graph: RepoGraph, changed_files: list[str]) -> dict[str, object]:
    """Compute the CI execution plan for ``changed_files`` against ``graph``."""
    non_skip = [
        p for p in changed_files if p and not _is_skip_path(Path(p).as_posix().lstrip("./"))
    ]
    if not non_skip:
        return _skip_plan()
    force_full, full_host_tests, seed_modules, direct_tests, direct_examples = (
        _classify_changed_paths(graph, non_skip)
    )
    if force_full:
        return _full_plan()
    affected_modules = _closure(graph, seed_modules)
    run_host_tests, host_targets, test_regex = _build_host_test_plan(
        graph, affected_modules, direct_tests, full_host_tests=full_host_tests
    )
    return {
        "mode": "scoped",
        "run_host_tests": run_host_tests,
        "host_targets": host_targets,
        "test_regex": test_regex,
        **_build_eil_board_plans(graph, non_skip, affected_modules, direct_examples),
    }


_GIT_TIMEOUT_S = 30
_GIT_REF_RE = re.compile(r"^[A-Za-z0-9._/^~@{}]+$")


def _validate_git_ref(ref: str, label: str) -> str:
    """Reject empty, dash-prefixed, or metacharacter git refs to prevent option injection."""
    if not ref or ref.startswith("-") or not _GIT_REF_RE.fullmatch(ref):
        msg = f"invalid git {label} ref: {ref!r}"
        raise ValueError(msg)
    return ref


def _git_changed_files(repo_root: Path, base: str, head: str) -> list[str]:
    """Return changed repo-relative paths between ``base`` and ``head``."""
    base_ref = _validate_git_ref(base, "base")
    head_ref = _validate_git_ref(head, "head")
    git_bin = shutil.which("git")
    if git_bin is None:
        msg = "git executable not found on PATH"
        raise RuntimeError(msg)
    mb = subprocess.run(  # noqa: S603
        [git_bin, "-C", str(repo_root), "merge-base", "--", base_ref, head_ref],
        capture_output=True,
        text=True,
        check=False,
        timeout=_GIT_TIMEOUT_S,
    )
    diff_base = mb.stdout.strip() if mb.returncode == 0 and mb.stdout.strip() else base_ref
    diff = subprocess.run(  # noqa: S603
        [git_bin, "-C", str(repo_root), "diff", "--name-only", diff_base, head_ref, "--"],
        capture_output=True,
        text=True,
        check=True,
        timeout=_GIT_TIMEOUT_S,
    )
    return [line.strip() for line in diff.stdout.splitlines() if line.strip()]


def _run_selftest() -> int:
    """Verify ref-injection guards and skip/full plan invariants offline."""
    for bad in ("", "-x", "--upload-pack=sh", "main;id", "main\nHEAD"):
        try:
            _validate_git_ref(bad, "base")
        except ValueError:
            continue
        print(f"select_affected.py --selftest: accepted bad ref {bad!r}", file=sys.stderr)
        return 1
    _validate_git_ref("origin/dev", "base")
    _validate_git_ref("HEAD~1", "head")
    empty_graph = RepoGraph(
        repo_root=Path(),
        modules={},
        module_rdeps={},
        examples_by_dir={},
        examples_by_name={},
        smoke_apps={},
        test_targets={},
        source_to_tests={},
        module_to_tests={},
    )
    if plan_affected(empty_graph, ["docs/README.md"])["mode"] != "skip":
        print("select_affected.py --selftest: docs-only did not skip", file=sys.stderr)
        return 1
    if plan_affected(empty_graph, ["build.zig"])["mode"] != "full":
        print("select_affected.py --selftest: build.zig did not trigger full", file=sys.stderr)
        return 1
    print("select_affected.py --selftest: PASS (ref-injection guard, skip/full invariants)")
    return 0


def _parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    """Parse CLI arguments."""
    parser = argparse.ArgumentParser(
        description="Select affected host test targets and per-board EIL apps."
    )
    parser.add_argument("--base", default="origin/dev", help="Base git ref/SHA.")
    parser.add_argument("--head", default="HEAD", help="Head git ref/SHA.")
    parser.add_argument(
        "--changed-files",
        nargs="*",
        default=None,
        help="Explicit repo-relative changed file paths (bypasses git diff).",
    )
    parser.add_argument(
        "--repo-root",
        type=Path,
        default=None,
        help="Override repository root directory.",
    )
    parser.add_argument(
        "--selftest",
        action="store_true",
        help="Verify ref-injection guards and planner invariants offline.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    """Run affected-target selection and print JSON to stdout."""
    args = _parse_args(argv)
    if args.selftest:
        return _run_selftest()
    repo_root = (
        args.repo_root.resolve()
        if args.repo_root is not None
        else Path(__file__).resolve().parents[2]
    )
    changed = (
        list(args.changed_files)
        if args.changed_files is not None
        else _git_changed_files(repo_root, args.base, args.head)
    )
    graph = build_repo_graph(repo_root)
    print(json.dumps(plan_affected(graph, changed), indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
