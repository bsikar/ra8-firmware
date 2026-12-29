#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Gate: source files shall not exceed a maintainability line cap (1000).

Per-function complexity and length limits keep individual routines small but
say nothing about the size of the *file* they live in: a source file can keep
small functions while growing into a multi-thousand-line god-file, or the same
body can be copy-pasted across siblings until each is enormous.

Scope is derived, not listed
-----------------------------------
The scope comes from :mod:`lint_targets`, which derives it from
``git ls-files`` plus per-file language detection (suffix, well-known basename,
or ``#!`` shebang).  A new top-level directory is covered the day it is added,
and an extensionless executable -- the ``scripts/git/commit-msg`` hook, for
instance -- cannot escape by having no suffix.

Zig inline test sections
------------------------
For ``.zig`` files, the first column-0 ``test`` block (``test "..." {``,
``test {``, or ``test decl {``) marks the test-tail boundary: production code
lives strictly above it, every ``test`` block and private helper at or below
it is excluded from the production line count, and any top-level ``pub ``
declaration below the first ``test`` block is a hard policy violation.

Waivers
-------
A generated file may waive the cap with a standalone comment in its head that
names a tracked generator and a recipe/reason. A hand-authored exception uses
the equally strict ``FILE-SIZE-OK: <reason>`` standalone-comment grammar.

Run::

    check_file_size.py                      # scan the whole tree
    check_file_size.py path/to/file.zig ... # scan listed files
    check_file_size.py --selftest           # prove it fires and stays quiet

Exit 0 if every file is at or below the cap, exit 1 (with a table) otherwise.
"""

from __future__ import annotations

import re
import sys
import tempfile
from pathlib import Path, PurePosixPath

sys.path.insert(0, str(Path(__file__).resolve().parent))
from lint_targets import REPO_ROOT, files_for, language_of

# Maintainability cap: a single source file should stay reviewable.
THRESHOLD_LINES = 1000

_HEAD_SCAN_LINES = 40
_COMMENT = r"(?:#|//|/\*+|\*)"
_GENERATED_RE = re.compile(
    rf"^\s*{_COMMENT}\s*@generated\s+by\s+"
    r"(?P<generator>[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)+)\s+"
    r"(?P<reason>\S.*?)\s*(?:\*/)?\s*$",
    re.IGNORECASE,
)
_FILE_SIZE_RE = re.compile(rf"^\s*{_COMMENT}\s*FILE-SIZE-OK\s*:\s*(?P<reason>\S.*?)\s*(?:\*/)?\s*$")
_GENERATED_HINT_RE = re.compile(rf"^\s*{_COMMENT}\s*@generated\b", re.IGNORECASE)
_FILE_SIZE_HINT_RE = re.compile(rf"^\s*{_COMMENT}\s*FILE-SIZE-OK\b", re.IGNORECASE)

# Column-0 Zig test block openers:
#   test { ... } / test {
#   test "name" { ... } / test "name" {
#   test decl_name { ... } / test decl_name {
_ZIG_TEST_START_RE = re.compile(
    r'^test(?:\s+"(?:[^"\\]|\\.)*"|\s+[A-Za-z_][A-Za-z0-9_]*)?\s*\{(.*)$'
)
_ZIG_PUB_TAIL_RE = re.compile(r"^pub[ \t]")


def _without_block_comments(text: str) -> str:
    """Remove C block comments without running a full lexer."""
    parts: list[str] = []
    cursor = 0
    while cursor < len(text):
        start = text.find("/*", cursor)
        if start < 0:
            parts.append(text[cursor:])
            break
        parts.append(text[cursor:start])
        end = text.find("*/", start + 2)
        if end < 0:
            break
        cursor = end + 2
    return "".join(parts)


def _has_substantive_generated_body(text: str) -> bool:
    """Require code/data beyond blank lines and standalone comment prose."""
    for raw in _without_block_comments(text).splitlines():
        line = raw.strip()
        if not line or line.startswith(("#", "//", "*")):
            continue
        return True
    return False


def _same_file_identity(artifact: Path, generator: Path) -> bool:
    """Return whether two resolved paths name the same filesystem object."""
    if artifact == generator:
        return True
    try:
        a_st = artifact.stat()
        g_st = generator.stat()
    except OSError:
        return False
    return (a_st.st_dev, a_st.st_ino) == (g_st.st_dev, g_st.st_ino)


def _parse_head_waivers(text: str) -> list[tuple[str, str]] | None:
    """Parse canonical head-waiver lines; return None on malformed waiver hints."""
    waivers: list[tuple[str, str]] = []
    for idx, line in enumerate(text.splitlines()[:_HEAD_SCAN_LINES]):
        raw = line.removeprefix("\ufeff") if idx == 0 else line
        gen = _GENERATED_RE.fullmatch(raw)
        fsz = _FILE_SIZE_RE.fullmatch(raw)
        if gen is not None:
            generator = gen.group("generator")
            norm = PurePosixPath(generator)
            if (
                norm.is_absolute()
                or ".." in norm.parts
                or not any(ch.isalnum() for ch in gen.group("reason"))
            ):
                return None
            waivers.append(("generated", generator))
        elif fsz is not None:
            if not any(ch.isalnum() for ch in fsz.group("reason")):
                return None
            waivers.append(("file-size", ""))
        elif _GENERATED_HINT_RE.match(raw) or _FILE_SIZE_HINT_RE.match(raw):
            return None
    return waivers


def _is_valid_generator_waiver(
    path: Path,
    repo_root: Path,
    generator: str,
    text: str,
    tracked_paths: frozenset[str],
) -> bool:
    """Verify a ``@generated by`` waiver names a real tracked non-self generator."""
    if generator not in tracked_paths or not _has_substantive_generated_body(text):
        return False
    gen_path = repo_root / generator
    if gen_path.is_symlink():
        return False
    try:
        resolved = gen_path.resolve(strict=True)
        resolved.relative_to(repo_root.resolve(strict=True))
        is_valid = resolved.is_file() and not _same_file_identity(path.resolve(), resolved)
    except (OSError, ValueError):
        return False
    return is_valid


def _path_has_effective_waiver(
    path: Path,
    repo_root: Path,
    tracked_paths: frozenset[str],
) -> bool:
    """Validate canonical head-waiver markers (`@generated by` / `FILE-SIZE-OK:`)."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
        resolved_path = path.resolve(strict=True)
        resolved_root = repo_root.resolve(strict=True)
    except OSError:
        return False
    try:
        artifact_path = resolved_path.relative_to(resolved_root).as_posix()
    except ValueError:
        artifact_path = path.name
    waivers = _parse_head_waivers(text)
    if waivers is None or len(waivers) != 1:
        return False
    kind, generator = waivers[0]
    if kind == "file-size":
        return True
    if artifact_path and generator == artifact_path:
        return False
    return _is_valid_generator_waiver(path, repo_root, generator, text, tracked_paths)


def _is_waived(path: Path, tracked_paths: frozenset[str]) -> bool:
    """Return whether the canonical head-waiver grammar accepts `path`."""
    return _path_has_effective_waiver(path, REPO_ROOT, tracked_paths)


def _raw_lines(text: str) -> list[str]:
    r"""Split text into physical lines preserving leading/trailing spaces (stripping one \\r)."""
    if not text:
        return []
    raw = text.removeprefix("\ufeff").split("\n")
    if raw and raw[-1] == "":
        raw.pop()
    return [line.removesuffix("\r") for line in raw]


def _count_zig_production_lines(text: str) -> tuple[int, bool]:
    """Count production lines above the first column-0 Zig ``test`` block.

    Returns ``(production_lines, has_pub_violation)``.
    The first column-0 ``test`` block (``test "..." {``, ``test {``, or
    ``test decl {``) marks the test-tail boundary: every ``test`` block and
    private helper at or below it is excluded from production line counts.
    If any line strictly below that first ``test`` block begins with ``"pub "``
    at column 0, ``has_pub_violation`` is True and lines are NOT excluded.
    """
    lines = _raw_lines(text)
    for idx, line in enumerate(lines):
        if _ZIG_TEST_START_RE.match(line) is not None:
            tail = lines[idx + 1 :]
            if any(_ZIG_PUB_TAIL_RE.match(tline) is not None for tline in tail):
                return len(lines), True
            return idx, False
    return len(lines), False


def _count_lines(path: Path) -> int:
    """Return the countable line count of `path`, or -1 if unreadable."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return -1
    if path.suffix == ".zig":
        count, _ = _count_zig_production_lines(text)
        return count
    return len(_raw_lines(text))


def _check_file(path: Path) -> tuple[int, bool]:
    """Return ``(countable_lines, pub_below_first_test_violation)``."""
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return -1, False
    if path.suffix == ".zig":
        return _count_zig_production_lines(text)
    return len(_raw_lines(text)), False


def _is_symlink_escaping(path: Path, anchor: Path) -> bool:
    """Return whether a symlink resolves outside ``anchor`` or is dangling."""
    if not path.is_symlink():
        return False
    try:
        resolved = path.resolve(strict=True)
        resolved.relative_to(anchor.resolve(strict=True))
    except (OSError, ValueError):
        return True
    return False


def _targets_from_args(args: list[str]) -> list[Path]:
    """Resolve explicitly named files / directories to a scan list (blocking symlink escapes)."""
    out: list[Path] = []
    for raw in args:
        path = Path(raw)
        if not path.is_absolute():
            path = REPO_ROOT / path
        if path.is_dir() and not path.is_symlink():
            out.extend(
                p
                for p in path.rglob("*")
                if not _is_symlink_escaping(p, path)
                and p.is_file()
                and language_of(_rel(p)) is not None
            )
        elif language_of(_rel(path)) is not None:
            out.append(path)
    return out


def _rel(path: Path) -> str:
    if path.is_absolute() and path.is_relative_to(REPO_ROOT):
        return str(path.relative_to(REPO_ROOT))
    return str(path)


def _all_targets() -> list[Path]:
    """Every first-party code file, derived from git + language detection."""
    grouped = files_for()
    return [REPO_ROOT / rel for paths in grouped.values() for rel in paths]


def over_cap(targets: list[Path]) -> list[tuple[int, str]]:
    """The (line count, path) of every unwaived file above the cap or violating test-tail rules."""
    over: list[tuple[int, str]] = []
    grouped = files_for()
    tracked_paths = frozenset(rel for paths in grouped.values() for rel in paths)
    for path in targets:
        # Language is re-checked here rather than trusted from the caller, so
        # the rule is the same however the file arrived -- derived scan,
        # explicit argument, or selftest fixture.
        if language_of(_rel(path)) is None or _is_waived(path, tracked_paths):
            continue
        count, pub_violation = _check_file(path)
        if count < 0:
            over.append((0, f"{_rel(path)} (unreadable or dangling symlink)"))
        elif pub_violation:
            over.append((count, f"{_rel(path)} (pub declaration below first test block)"))
        elif count > THRESHOLD_LINES:
            over.append((count, _rel(path)))
    over.sort(reverse=True)
    return over


# ---------------------------------------------------------------------------
# Selftest -- asserts BOTH directions before the real scan is trusted.
# ---------------------------------------------------------------------------


# (filename, body, expected finding count, what the case proves)
_OVER = THRESHOLD_LINES + 1
_PROD_HALF = 600
_TAIL_OVER = 500

_SELFTEST_CASES = (
    ("over.c", "x\n" * _OVER, 1, "a C file over the cap fires"),
    ("under.c", "x\n" * THRESHOLD_LINES, 0, "a C file exactly at the cap is clean"),
    ("over.py", "x\n" * _OVER, 1, "a Python file over the cap fires"),
    ("over.sh", "x\n" * _OVER, 1, "a shell file over the cap fires"),
    ("over.zig", "const x: u32 = 1;\n" * _OVER, 1, "a Zig file over the cap fires"),
    ("over.md", "x\n" * _OVER, 0, "Markdown is prose and out of scope"),
    ("over.json", "x\n" * _OVER, 0, "a data file is out of scope"),
    (
        "gen.py",
        "# @generated by tools/generator.py -- fixture recipe\n" + "x\n" * _OVER,
        0,
        "a canonical generated marker waives when its generator resolves",
    ),
    (
        "marker_only.py",
        "# @generated by tools/generator.py -- fixture recipe\n" + "\n" * _OVER,
        1,
        "a marker followed only by blank lines does not waive",
    ),
    (
        "comment_only.py",
        "# @generated by tools/generator.py -- fixture recipe\n" + "# fixture\n" * _OVER,
        1,
        "a marker followed only by comments does not waive",
    ),
    (
        "waived.py",
        "# FILE-SIZE-OK: justified\n" + "x\n" * _OVER,
        0,
        "the FILE-SIZE-OK marker waives",
    ),
    (
        "deep.py",
        "# marker far below the head\n" * 40
        + "# @generated by tools/generator.py -- fixture recipe\n"
        + "x\n" * _OVER,
        1,
        "a marker below the head does not waive",
    ),
    (
        "prose.py",
        'text = "@generated by tools/generator.py -- string data"\n' + "x\n" * _OVER,
        1,
        "generated prose/string data does not waive",
    ),
    (
        "bare.py",
        "# @generated\n" + "x\n" * _OVER,
        1,
        "a generator-less marker does not waive",
    ),
    # --- First column-0 `test` block boundary cases ---
    (
        "first_test_excludes_tail.zig",
        "const a: u32 = 1;\n" * _PROD_HALF
        + 'test "boundary" {\n    _ = a;\n}\n'
        + "const helper: u32 = 2;\n" * _TAIL_OVER,
        0,
        "first column-0 test block excludes trailing tests and private helpers",
    ),
    (
        "first_test_crlf.zig",
        "const a: u32 = 1;\r\n" * _PROD_HALF
        + 'test "boundary" {\r\n    _ = a;\r\n}\r\n'
        + "const helper: u32 = 2;\r\n" * _TAIL_OVER,
        0,
        "first column-0 test block with CRLF excludes trailing lines",
    ),
    (
        "first_test_unnamed.zig",
        "const a: u32 = 1;\n" * _PROD_HALF
        + "test {\n    _ = a;\n}\n"
        + "fn helper() void {}\n" * _TAIL_OVER,
        0,
        "unnamed column-0 test block starts the excluded tail",
    ),
    (
        "first_test_ident.zig",
        "const a: u32 = 1;\n" * _PROD_HALF
        + "test my_decl {\n    _ = a;\n}\n"
        + "fn helper() void {}\n" * _TAIL_OVER,
        0,
        "decl-named column-0 test block starts the excluded tail",
    ),
    (
        "comment_marker_ignored.zig",
        "const a: u32 = 1;\n" * _PROD_HALF
        + "// --- tests ---\n"
        + "const helper: u32 = 2;\n" * _TAIL_OVER,
        1,
        "legacy // --- tests --- comment is no longer a boundary",
    ),
    (
        "indented_test_ignored.zig",
        "const a: u32 = 1;\n" * _PROD_HALF
        + '    test "indented" {}\n'
        + "const after: u32 = 2;\n" * _TAIL_OVER,
        1,
        "indented test line does not start the excluded tail",
    ),
    (
        "testing_ident_ignored.zig",
        "const a: u32 = 1;\n" * _PROD_HALF
        + "const testing_x = 1;\n"
        + "test_helper = 2;\n" * _TAIL_OVER,
        1,
        "test-prefixed identifier does not start the excluded tail",
    ),
    (
        "pub_below_first_test.zig",
        'const a: u32 = 1;\ntest "first" {}\npub fn leaked() void {}\n',
        1,
        "top-level pub below first test block fails even under the line cap",
    ),
    (
        "prod_over_cap_with_test.zig",
        "const a: u32 = 1;\n" * _OVER + 'test "named block" {\n    _ = a;\n}\n',
        1,
        "Zig file whose production lines exceed the cap still fires with inline tests",
    ),
    (
        "waived_crlf.py",
        "# FILE-SIZE-OK: justified\r\n" + "x\r\n" * _OVER,
        0,
        "FILE-SIZE-OK head waiver works with Windows CRLF endings",
    ),
    (
        "gen_crlf.py",
        "# @generated by tools/generator.py -- crlf recipe\r\n" + "x\r\n" * _OVER,
        0,
        "canonical @generated head waiver works with Windows CRLF endings",
    ),
    (
        "pub_below_test_crlf.zig",
        'const a: u32 = 1;\r\ntest "first" {}\r\npub fn leaked() void {}\r\n',
        1,
        "top-level pub below first test block with CRLF fails",
    ),
    (
        "pub_tab_below_test.zig",
        'const a: u32 = 1;\ntest "first" {}\npub\tfn leaked() void {}\n',
        1,
        "tab-separated pub declaration below first test block fails",
    ),
    (
        "bom_pub_below_test.zig",
        '\ufefftest "bom" {}\npub fn leaked() void {}\n',
        1,
        "UTF-8 BOM before first test block still enforces pub-below-test rule",
    ),
)


def _selftest_cap(cases: tuple) -> list[str]:
    """Run the threshold / waiver / scope fixtures and return any failures."""
    failures: list[str] = []
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for name, body, expected, description in cases:
            path = root / name
            path.write_bytes(body.encode("utf-8"))
            # The production helper requires generated provenance to resolve
            # beneath REPO_ROOT. Use a real tracked generator in these local
            # fixtures by substituting its path rather than weakening that rule.
            if "tools/generator.py" in body:
                tracked = REPO_ROOT / "tools" / "ra8_gen" / "src" / "bluenoise_mask.zig"
                rewritten = body.replace("tools/generator.py", str(tracked.relative_to(REPO_ROOT)))
                path.write_bytes(rewritten.encode("utf-8"))
            got = len(over_cap([path]))
            path.unlink()
            if got != expected:
                failures.append(f"  FAIL {description}: expected {expected}, got {got}")

        # A shebang script with no suffix is code. This is the case a
        # suffix-only scope silently drops -- and scripts/git/commit-msg is
        # 677 lines of exactly it.
        hook = root / "pre-commit-like"
        hook.write_text("#!/usr/bin/env bash\n" + "x\n" * (THRESHOLD_LINES + 1))
        if len(over_cap([hook])) != 1:
            failures.append("  FAIL an extensionless shebang script is in scope")

        # Unreadable / dangling symlink passed explicitly must fail loud, not silently pass.
        dangling = root / "dangling.zig"
        dangling.symlink_to(root / "does_not_exist.zig")
        if len(over_cap([dangling])) != 1:
            failures.append("  FAIL dangling symlink silently passed over_cap()")

        # Symlink inside a scanned subdir pointing outside the root must not be followed.
        outside = root / "outside_over.py"
        outside.write_text("x\n" * _OVER, encoding="utf-8")
        scan_dir = root / "sub"
        scan_dir.mkdir()
        escaped = scan_dir / "escape.py"
        escaped.symlink_to(outside)
        if _targets_from_args([str(scan_dir)]):
            failures.append("  FAIL directory scan followed symlink escaping scanned root")
    return failures


def _selftest_scope() -> tuple[list[str], dict[str, list[str]]]:
    """Assert the live scope still resolves files for every known language.

    Zero files for a language is always a broken enumeration, never a clean
    tree -- the failure mode this checker was rewritten to end.
    """
    grouped = files_for()
    failures = [
        f"  FAIL live scope: language {lang!r} resolved to zero files"
        for lang, paths in grouped.items()
        if not paths
    ]
    return failures, grouped


def _selftest() -> int:
    """Prove the cap fires, the waivers work, and the scope reaches every language."""
    failures = _selftest_cap(_SELFTEST_CASES)
    scope_failures, grouped = _selftest_scope()
    failures.extend(scope_failures)

    if failures:
        print("check_file_size.py: --selftest FAILED", file=sys.stderr)
        print("\n".join(failures), file=sys.stderr)
        return 1
    print(
        f"check_file_size.py: --selftest OK ({len(_SELFTEST_CASES) + 1} cases both "
        f"directions; live scope covers {len(grouped)} language(s), "
        f"{sum(len(p) for p in grouped.values())} file(s))"
    )
    return 0


def main(argv: list[str]) -> int:
    """Fail any file over the line cap, or with ``--selftest`` prove the gate still fires.

    Returns 0 when every scanned file is within the cap, 1 when one or more
    exceed it, and 2 when there was nothing to scan at all.
    """
    args = argv[1:]
    if "--selftest" in args:
        return _selftest()

    targets = _targets_from_args(args) if args else _all_targets()
    if not targets:
        print("check_file_size.py: FATAL -- no files to scan", file=sys.stderr)
        return 2

    over = over_cap(targets)
    if not over:
        print(
            f"check_file_size.py: {len(targets)} file(s) scanned, "
            f"none over {THRESHOLD_LINES} lines."
        )
        return 0

    print(
        f"check_file_size.py: {len(over)} file(s) exceed the {THRESHOLD_LINES}-line cap:\n",
        file=sys.stderr,
    )
    print("  lines  file", file=sys.stderr)
    for count, path in over:
        print(f"  {count:5d}  {path}", file=sys.stderr)
    print(
        "\nSplit the file along its responsibilities, or extract a shared "
        "helper if the bulk is duplicated.  Generated files may carry a "
        "@generated marker; a justified hand-authored file may use FILE-SIZE-OK.",
        file=sys.stderr,
    )
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
