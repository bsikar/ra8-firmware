#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Gate: assert every pinned host tool resolves to its project-pinned version.

Why this exists
----------------------
The self-hosted runner and the dev box resolve tools through PATH, and PATH
differs between a login shell and a non-interactive one. Measured on the dev
box, ``ssh dev '<cmd>'`` and ``ssh dev 'bash -lc "<cmd>"'`` resolved DIFFERENT
binaries: shellcheck 0.9.0 vs 0.11.0, shfmt 3.6.0 vs 3.13.1, ruff absent vs
0.16.10. A gate run through the wrong PATH produces findings CI never
reproduces, or -- worse -- misses findings CI has. ``use_pinned_tool_path`` in
the ra8-ci gate (bsikar/ra8-ci, scripts/ci.sh) makes the resolution deterministic;
this check makes the WRONG version FAIL LOUD rather than pass quietly, the same
class of hole as a gate exiting 0 while the tool its enforcement needs is
missing.

Single source of truth
-----------------------
The pinned versions are not restated here. Native host toolchain pins and
per-architecture SHA-256 digests are read from ``ci/toolchain.json``; Python
tool pins come from the exact direct dependencies in ``pyproject.toml`` and
their transitive closure is committed in ``uv.lock``.

Comparison modes
----------------
* ``exact``     -- version string must equal the pin (zig, just, ruff,
                   shellcheck, shfmt, yamllint). These are the tools whose
                   behavior or findings drift with the exact version.
* ``major``     -- major must equal the pin (reserved for major-pinned tool
                   families).

Non-vacuity
-----------
``--selftest`` builds fake tools that report chosen versions, then asserts the
comparator returns the right verdict for a match AND a mismatch in every mode,
plus a missing tool and malformed manifest fixtures. Sabotaging the comparator
(making it always pass) turns the selftest red instead of letting a broken
check report success forever.

Run::

    check_tool_versions.py                 # verify every pinned tool
    check_tool_versions.py ruff shellcheck # verify only the named tools
    check_tool_versions.py --all           # verify every pinned tool (explicit)
    check_tool_versions.py --selftest       # prove the comparator both ways

Exit 0 when every requested tool matches its pin, 1 when any tool is missing or
the wrong version, 2 when the pin source itself cannot be read.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
from dataclasses import dataclass
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TOOLCHAIN_MANIFEST = REPO_ROOT / "ci" / "toolchain.json"
PYPROJECT = REPO_ROOT / "pyproject.toml"

EXIT_OK = 0
EXIT_FAIL = 1
EXIT_CONFIG = 2

TOOL_TIMEOUT_SECONDS = 30
FAKE_TOOL_MODE = 0o755

MODE_EXACT = "exact"
MODE_MAJOR = "major"

TOOLCHAIN_SCHEMA_VERSION = 1
REQUIRED_ARCHES = ("x86_64", "aarch64")

# First dotted-number token (requires at least one dot, so a "2013-2023"
# copyright range in a --version banner is never mistaken for the version).
_VERSION_RE = re.compile(r"\d+(?:\.\d+)+")
_SHA256_RE = re.compile(r"^[0-9a-f]{64}$")


@dataclass(frozen=True)
class ToolSpec:
    """One pinned tool: how to resolve it, run it, and judge its version.

    Attributes:
        binary: Executable resolved on PATH (e.g. "ruff", "zig").
        expected: The pinned version, or the pinned major for major mode.
        mode: Comparison mode (MODE_EXACT / MODE_MAJOR).
        source: Human-readable origin of the pin, shown in failure messages.
        version_args: Argument vector that makes the binary print its version.
    """

    binary: str
    expected: str
    mode: str
    source: str
    version_args: tuple[str, ...] = ("--version",)


def _read_toolchain_manifest(path: Path = TOOLCHAIN_MANIFEST) -> dict[str, object]:
    """Read and validate the schema_version 1 toolchain pin manifest.

    Args:
        path: Path to ``ci/toolchain.json``.

    Returns:
        Mapping of tool name to its raw manifest entry.

    Raises:
        FileNotFoundError: When the toolchain manifest is absent.
        ValueError: When the manifest JSON or top-level schema is invalid.
    """
    if not path.is_file():
        message = f"pinned-version source of truth missing: {path}"
        raise FileNotFoundError(message)
    try:
        document = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        message = f"invalid JSON in {path}: {exc}"
        raise ValueError(message) from exc
    if not isinstance(document, dict):
        message = f"{path} must contain a JSON object"
        raise TypeError(message)
    schema_version = document.get("schema_version")
    if schema_version != TOOLCHAIN_SCHEMA_VERSION or isinstance(schema_version, bool):
        message = (
            f"{path} schema_version must be {TOOLCHAIN_SCHEMA_VERSION}, found {schema_version!r}"
        )
        raise ValueError(message)
    tools = document.get("tools")
    if not isinstance(tools, dict):
        message = f"{path} must contain a 'tools' object"
        raise TypeError(message)
    return tools


def _toolchain_version(tools: dict[str, object], key: str) -> str:
    """Return the validated pinned version for `key` from `tools`.

    Args:
        tools: The ``tools`` mapping loaded from ``ci/toolchain.json``.
        key: Tool key inside ``tools`` (e.g. ``"zig"``, ``"just"``).

    Returns:
        The pinned version string.

    Raises:
        ValueError: When `key` is absent or its version/sha256 entries are malformed.
    """
    entry = tools.get(key)
    if not isinstance(entry, dict):
        message = f"ci/toolchain.json no longer pins {key}; update {Path(__file__).name}"
        raise TypeError(message)
    version = entry.get("version")
    if not isinstance(version, str) or not _VERSION_RE.fullmatch(version):
        message = f"ci/toolchain.json tool {key!r} has invalid version {version!r}"
        raise ValueError(message)
    digests = entry.get("sha256")
    if not isinstance(digests, dict):
        message = f"ci/toolchain.json tool {key!r} is missing 'sha256' object"
        raise TypeError(message)
    for arch in REQUIRED_ARCHES:
        digest = digests.get(arch)
        if not isinstance(digest, str) or not _SHA256_RE.fullmatch(digest):
            message = f"ci/toolchain.json tool {key!r} has invalid sha256[{arch!r}]"
            raise ValueError(message)
    return version


def _toolchain_spec(
    tools: dict[str, object],
    binary: str,
    key: str,
    version_args: tuple[str, ...] = ("--version",),
) -> ToolSpec:
    """Build an exact ToolSpec sourced from ``ci/toolchain.json``.

    Args:
        tools: Parsed ``tools`` map from ``ci/toolchain.json``.
        binary: Executable name resolved on PATH.
        key: Tool key inside ``ci/toolchain.json``.
        version_args: Argument vector that makes the binary print its version.

    Returns:
        The assembled ToolSpec.
    """
    return ToolSpec(
        binary,
        _toolchain_version(tools, key),
        MODE_EXACT,
        f"ci/toolchain.json:{key}",
        version_args,
    )


def _literal_shell_assignment(script: str, variable: str) -> str:
    """Return one simple quoted shell assignment, rejecting drift-prone forms."""
    normalized = script.replace("\r\n", "\n").replace("\r", "\n")
    pattern = re.compile(
        rf'^[ \t]*{re.escape(variable)}="(?P<value>[A-Za-z0-9._-]+)"[ \t]*$',
        re.MULTILINE,
    )
    matches = list(pattern.finditer(normalized))
    if len(matches) != 1:
        message = f"expected exactly one literal {variable} assignment, found {len(matches)}"
        raise ValueError(message)
    return matches[0].group("value")


def _python_pin(package: str, pyproject: Path = PYPROJECT) -> str:
    """Read one and only one exact direct Python dependency declaration."""
    document = tomllib.loads(pyproject.read_text(encoding="utf-8"))
    groups = document.get("dependency-groups", {})
    if not isinstance(groups, dict):
        message = f"{pyproject} has no dependency-groups table"
        raise TypeError(message)
    normalized = package.lower().replace("_", "-")
    matches: list[str] = []
    for entries in groups.values():
        if not isinstance(entries, list):
            continue
        for entry in entries:
            if not isinstance(entry, str):
                continue
            parsed = re.fullmatch(r"([A-Za-z0-9][A-Za-z0-9._-]*)(.*)", entry.strip())
            if parsed is None:
                continue
            name, declaration = parsed.groups()
            if name.lower().replace("_", "-") == normalized:
                matches.append(declaration)
    if len(matches) != 1:
        message = f"expected one direct {package} declaration in {pyproject}, found {matches}"
        raise ValueError(message)
    exact = re.fullmatch(r"==([0-9][A-Za-z0-9.!+_-]*)", matches[0])
    if exact is None:
        message = f"{package} must have one bare exact == pin, found {matches[0]!r}"
        raise ValueError(message)
    return exact.group(1)


def _python_spec(binary: str, package: str) -> ToolSpec:
    """Build an exact tool spec from the locked Python project metadata.

    Args:
        binary: Executable resolved on PATH.
        package: Distribution carrying the executable.

    Returns:
        Exact ToolSpec sourced from pyproject.toml.
    """
    return ToolSpec(binary, _python_pin(package), MODE_EXACT, f"pyproject.toml:{package}")


def build_specs() -> list[ToolSpec]:
    """Assemble the pinned-tool registry from ci/toolchain.json and pyproject.toml.

    Returns:
        Every pinned tool the CI gates resolve, each with its comparison rule.

    Raises:
        FileNotFoundError: When ci/toolchain.json or pyproject.toml is missing.
        ValueError: When a pin the registry needs is absent or malformed.
    """
    tools = _read_toolchain_manifest()
    return [
        _toolchain_spec(tools, "just", "just"),
        _python_spec("ruff", "ruff"),
        _toolchain_spec(tools, "shellcheck", "shellcheck"),
        _toolchain_spec(tools, "shfmt", "shfmt"),
        _python_spec("yamllint", "yamllint"),
        # `zig --version` is not a thing: the toolchain spells it `zig version`.
        _toolchain_spec(tools, "zig", "zig", ("version",)),
    ]


def _extract_version(text: str) -> str | None:
    """Return the first dotted version token in `text`, or None.

    Args:
        text: Combined stdout/stderr from a tool's version command.

    Returns:
        The first ``N.N[.N...]`` token, or None when none is present.
    """
    match = _VERSION_RE.search(text)
    return match.group(0) if match else None


def _major(version: str) -> int:
    """Return the integer major component of a dotted `version`.

    Args:
        version: A dotted version string such as "18.1.8".

    Returns:
        The leading integer component.
    """
    return int(version.split(".", 1)[0])


def _matches(got: str, spec: ToolSpec) -> bool:
    """Return whether resolved version `got` satisfies `spec`.

    Args:
        got: The version parsed from the tool.
        spec: The pinned expectation and comparison mode.

    Returns:
        True when `got` meets the pin under `spec.mode`.

    Raises:
        ValueError: When `spec.mode` is not a known comparison mode.
    """
    if spec.mode == MODE_EXACT:
        return got == spec.expected
    if spec.mode == MODE_MAJOR:
        return _major(got) == int(spec.expected)
    message = f"unknown comparison mode {spec.mode!r}"
    raise ValueError(message)


def _run_version(path: str, spec: ToolSpec) -> tuple[int, str]:
    """Run the tool's version command and return ``(returncode, combined_output)``.

    Args:
        path: Absolute path to the resolved binary.
        spec: The tool spec (supplies the version arguments).

    Returns:
        Tuple of process exit code and concatenated stdout/stderr output.
    """
    proc = subprocess.run(  # noqa: S603 -- resolved absolute path, fixed argv
        [path, *spec.version_args],
        capture_output=True,
        text=True,
        check=False,
        timeout=TOOL_TIMEOUT_SECONDS,
    )
    return (proc.returncode, proc.stdout + proc.stderr)


def verify(spec: ToolSpec) -> tuple[bool, str]:
    """Resolve one pinned tool and judge its version against the pin.

    Args:
        spec: The pinned tool to check.

    Returns:
        A ``(passed, message)`` pair; `passed` is False for a missing tool, a
        non-zero exit code, an unreadable version, or a version mismatch.
    """
    path = shutil.which(spec.binary)
    if path is None:
        missing = f"{spec.binary}: NOT FOUND on PATH (want {spec.expected}, pin {spec.source})"
        return (False, missing)
    try:
        returncode, output = _run_version(path, spec)
    except (OSError, subprocess.SubprocessError) as exc:
        return (False, f"{spec.binary}: version command failed at {path} ({exc})")
    if returncode != 0:
        return (False, f"{spec.binary}: version command exited {returncode} at {path}")
    got = _extract_version(output)
    if got is None:
        return (False, f"{spec.binary}: could not parse a version at {path}")
    rule = spec.mode
    if _matches(got, spec):
        return (True, f"{spec.binary} {got} [{rule} {spec.expected}] {path}")
    return (False, f"{spec.binary} {got} != [{rule} {spec.expected}] pin {spec.source} at {path}")


def _run_checks(specs: list[ToolSpec]) -> int:
    """Verify each spec, print one line per tool, and return the aggregate code.

    Args:
        specs: The tool specs to verify.

    Returns:
        EXIT_OK when all pass; EXIT_FAIL when any tool is missing or mismatched.
    """
    failed = 0
    for spec in specs:
        ok, message = verify(spec)
        if ok:
            sys.stdout.write(f"PASS {message}\n")
        else:
            sys.stderr.write(f"FAIL {message}\n")
            failed += 1
    if failed:
        sys.stderr.write(f"check_tool_versions.py: {failed} tool(s) failed the version pin.\n")
        return EXIT_FAIL
    print(f"check_tool_versions.py: {len(specs)} pinned tool(s) match their pin.")
    return EXIT_OK


def _select_specs(names: list[str], specs: list[ToolSpec]) -> list[ToolSpec]:
    """Return the specs whose binary is in `names`, failing on an unknown name.

    Args:
        names: Requested tool binary names.
        specs: The full registry.

    Returns:
        The subset of `specs` whose binary is named in `names`.

    Raises:
        ValueError: When a requested name is not a pinned tool.
    """
    by_name = {spec.binary: spec for spec in specs}
    chosen: list[ToolSpec] = []
    for name in names:
        if name not in by_name:
            known = ", ".join(sorted(by_name))
            message = f"unknown pinned tool {name!r}; known: {known}"
            raise ValueError(message)
        chosen.append(by_name[name])
    return chosen


def _family_binary(family: str, specs: list[ToolSpec]) -> str:
    """Return the one major-pinned binary owned by a tool family.

    Args:
        family: Binary family prefix, for example ``clang-tidy``.
        specs: The full registry derived from the owning pin sources.

    Returns:
        The exact versioned binary name, for example ``clang-tidy-18``.

    Raises:
        ValueError: When the family is absent, ambiguous, not major-pinned, or
            its binary name does not encode the registered major exactly.
    """
    prefix = f"{family}-"
    matches = [spec for spec in specs if spec.binary.startswith(prefix)]
    if len(matches) != 1:
        message = f"expected one {family!r} family pin, found {len(matches)}"
        raise ValueError(message)
    spec = matches[0]
    if spec.mode != MODE_MAJOR:
        message = f"{spec.binary} uses {spec.mode!r}, not the required major pin"
        raise ValueError(message)
    expected_binary = f"{family}-{spec.expected}"
    if spec.binary != expected_binary:
        message = (
            f"{family!r} family binary {spec.binary!r} does not encode "
            f"registered major {spec.expected!r}"
        )
        raise ValueError(message)
    return spec.binary


# ---------------------------------------------------------------------------
# Selftest -- prove the comparator is non-vacuous in every mode, both ways.
# ---------------------------------------------------------------------------


def _write_fake(dir_path: Path, name: str, version_line: str) -> None:
    """Create an executable fake tool that prints `version_line` for --version.

    Args:
        dir_path: Directory to create the fake in (the caller puts it on PATH).
        name: Executable base name.
        version_line: The single line the fake prints.
    """
    script = dir_path / name
    script.write_text(f'#!/bin/sh\necho "{version_line}"\n', encoding="utf-8")
    script.chmod(FAKE_TOOL_MODE)


def _selftest_cases() -> list[tuple[ToolSpec, bool]]:
    """Return the crafted ``(spec, expected_pass)`` selftest cases.

    Returns:
        A case per mode in each direction, plus a deliberately missing tool.
    """
    return [
        (ToolSpec("ra8_fake_exact", "1.2.3", MODE_EXACT, "selftest"), True),
        (ToolSpec("ra8_fake_exact", "9.9.9", MODE_EXACT, "selftest"), False),
        (ToolSpec("ra8_fake_major18", "18", MODE_MAJOR, "selftest"), True),
        (ToolSpec("ra8_fake_major19", "18", MODE_MAJOR, "selftest"), False),
        (ToolSpec("ra8_fake_zig_match", "0.17.0", MODE_EXACT, "selftest", ("version",)), True),
        (ToolSpec("ra8_fake_zig_mismatch", "0.17.0", MODE_EXACT, "selftest", ("version",)), False),
        (ToolSpec("ra8_fake_crlf", "1.2.3", MODE_EXACT, "selftest"), True),
        (ToolSpec("ra8_fake_nonzero", "1.2.3", MODE_EXACT, "selftest"), False),
        (ToolSpec("ra8_fake_noversion", "1.2.3", MODE_EXACT, "selftest"), False),
        (ToolSpec("ra8_fake_absent", "1.0.0", MODE_EXACT, "selftest"), False),
    ]


def _run_selftest_cases() -> list[str]:
    """Verify every crafted case against fake tools on a temporary PATH.

    Returns:
        A list of failure descriptions; empty when the comparator is correct.
    """
    failures: list[str] = []
    saved_path = os.environ.get("PATH", "")
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        _write_fake(tmp_dir, "ra8_fake_exact", "faketool 1.2.3")
        _write_fake(tmp_dir, "ra8_fake_major18", "Ubuntu LLVM version 18.1.8")
        _write_fake(tmp_dir, "ra8_fake_major19", "Ubuntu LLVM version 19.1.0")
        _write_fake(tmp_dir, "ra8_fake_zig_match", "0.17.0")
        _write_fake(tmp_dir, "ra8_fake_zig_mismatch", "0.16.0")
        _write_fake(tmp_dir, "ra8_fake_crlf", "faketool 1.2.3\r")
        _write_fake(tmp_dir, "ra8_fake_noversion", "faketool (no version)")
        nonzero_script = tmp_dir / "ra8_fake_nonzero"
        nonzero_script.write_text(
            '#!/bin/sh\necho "error loading libfoo.so.1.2.3" >&2\nexit 1\n',
            encoding="utf-8",
        )
        nonzero_script.chmod(FAKE_TOOL_MODE)
        os.environ["PATH"] = f"{tmp_dir}{os.pathsep}{saved_path}"
        try:
            for spec, want_pass in _selftest_cases():
                got_pass, message = verify(spec)
                if got_pass != want_pass:
                    want = "pass" if want_pass else "fail"
                    detail = f"{spec.binary} [{spec.mode} {spec.expected}] want {want}: {message}"
                    failures.append(f"  {detail}")
        finally:
            os.environ["PATH"] = saved_path
    return failures


def _toolchain_manifest_failures() -> list[str]:
    """Prove ci/toolchain.json parsing accepts valid pins and rejects drift."""
    failures: list[str] = []
    try:
        specs = build_specs()
    except (FileNotFoundError, TypeError, ValueError) as exc:
        failures.append(f"  repo toolchain manifest failed to load: {exc}")
    else:
        names = {spec.binary for spec in specs}
        expected_names = {"just", "ruff", "shellcheck", "shfmt", "yamllint", "zig"}
        if names != expected_names:
            failures.append(
                f"  repo specs mismatch: got {sorted(names)}, want {sorted(expected_names)}"
            )

    good_sha = "a" * 64
    good_digests = {"x86_64": good_sha, "aarch64": good_sha}
    fixtures: dict[str, tuple[object, bool]] = {
        "valid": (
            {"schema_version": 1, "tools": {"zig": {"version": "0.17.0", "sha256": good_digests}}},
            True,
        ),
        "bad-schema": (
            {"schema_version": 2, "tools": {"zig": {"version": "0.17.0", "sha256": good_digests}}},
            False,
        ),
        "bool-schema": (
            {
                "schema_version": True,
                "tools": {"zig": {"version": "0.17.0", "sha256": good_digests}},
            },
            False,
        ),
        "missing-tool": ({"schema_version": 1, "tools": {}}, False),
        "bad-version": (
            {"schema_version": 1, "tools": {"zig": {"version": "latest", "sha256": good_digests}}},
            False,
        ),
        "bad-sha256": (
            {
                "schema_version": 1,
                "tools": {
                    "zig": {
                        "version": "0.17.0",
                        "sha256": {"x86_64": "not-a-sha", "aarch64": good_sha},
                    }
                },
            },
            False,
        ),
        "missing-arch": (
            {
                "schema_version": 1,
                "tools": {"zig": {"version": "0.17.0", "sha256": {"x86_64": good_sha}}},
            },
            False,
        ),
    }
    with tempfile.TemporaryDirectory() as tmp:
        fixture = Path(tmp) / "toolchain.json"
        for label, (payload, should_pass) in fixtures.items():
            fixture.write_text(json.dumps(payload), encoding="utf-8")
            try:
                tools = _read_toolchain_manifest(fixture)
                version = _toolchain_version(tools, "zig")
            except (FileNotFoundError, TypeError, ValueError):
                passed = False
            else:
                passed = version == "0.17.0"
            if passed != should_pass:
                failures.append(f"  toolchain manifest fixture {label!r} judged {passed}")
    return failures


def _python_pin_failures() -> list[str]:
    """Prove exact direct-pin parsing rejects every ambiguous declaration."""
    fixtures = {
        "valid": (["ruff==1.2.3"], True),
        "missing": (["other==1.2.3"], False),
        "duplicate-same": (["ruff==1.2.3", "ruff==1.2.3"], False),
        "duplicate-different": (["ruff==1.2.3", "ruff==9.9.9"], False),
        "loose-plus-exact": (["ruff>=1", "ruff==1.2.3"], False),
        "loose": (["ruff>=1.2.3"], False),
        "url": (["ruff @ https://example.invalid/ruff.whl"], False),
        "malformed": (["ruff===1.2.3"], False),
    }
    failures: list[str] = []
    with tempfile.TemporaryDirectory() as tmp:
        fixture = Path(tmp) / "pyproject.toml"
        for label, (entries, should_pass) in fixtures.items():
            joined = '", "'.join(entries)
            fixture.write_text(f'[dependency-groups]\ndev = ["{joined}"]\n', encoding="utf-8")
            try:
                value = _python_pin("ruff", fixture)
            except (TypeError, ValueError):
                passed = False
            else:
                passed = value == "1.2.3"
            if passed != should_pass:
                failures.append(f"  Python pin fixture {label!r} judged {passed}")
    return failures


def _shell_assignment_failures() -> list[str]:
    """Prove indented literals pass while dynamic, duplicate, and loose forms fire."""
    cases: dict[str, tuple[str, str | None]] = {
        "indented literal": ('  PINNED_VERSION="1.2.3"\n', "1.2.3"),
        "column-zero literal": ('PINNED_VERSION="1.2.3"\n', "1.2.3"),
        "crlf literal": ('  PINNED_VERSION="1.2.3"\r\n', "1.2.3"),
        "dynamic": ('  PINNED_VERSION="${VERSION}"\n', None),
        "duplicate": (
            'PINNED_VERSION="1.2.3"\n  PINNED_VERSION="1.2.3"\n',
            None,
        ),
        "trailing command": ('PINNED_VERSION="1.2.3"; run_tool\n', None),
    }
    failures: list[str] = []
    for label, (fixture, expected) in cases.items():
        try:
            actual = _literal_shell_assignment(fixture, "PINNED_VERSION")
        except ValueError:
            actual = None
        if actual != expected:
            failures.append(f"  shell assignment fixture {label!r} returned {actual!r}")
    return failures


def _family_binary_failures() -> list[str]:
    """Prove family lookup accepts one exact major pin and rejects drift.

    Returns:
        A list of failure descriptions; empty when the lookup is two-sided.
    """
    failures: list[str] = []
    valid = [ToolSpec("clang-tidy-18", "18", MODE_MAJOR, "selftest")]
    try:
        selected = _family_binary("clang-tidy", valid)
    except ValueError as exc:
        failures.append(f"  valid family pin was rejected: {exc}")
    else:
        if selected != "clang-tidy-18":
            failures.append(f"  valid family pin resolved as {selected!r}")

    invalid_cases = {
        "absent": [],
        "ambiguous": [
            *valid,
            ToolSpec("clang-tidy-19", "19", MODE_MAJOR, "selftest"),
        ],
        "wrong-mode": [ToolSpec("clang-tidy-18", "18", MODE_EXACT, "selftest")],
        "name-major-drift": [ToolSpec("clang-tidy-19", "18", MODE_MAJOR, "selftest")],
    }
    for label, specs in invalid_cases.items():
        try:
            _family_binary("clang-tidy", specs)
        except ValueError:
            continue
        failures.append(f"  invalid family fixture {label!r} was accepted")
    return failures


def selftest() -> int:
    """Prove the version comparator fires in both directions for every mode.

    Returns:
        EXIT_OK when every crafted case (match and mismatch in each mode, plus a
        missing tool and toolchain manifest validation) yields the expected
        verdict; EXIT_FAIL otherwise.
    """
    failures = (
        _run_selftest_cases()
        + _toolchain_manifest_failures()
        + _python_pin_failures()
        + _shell_assignment_failures()
        + _family_binary_failures()
    )
    if failures:
        sys.stderr.write("check_tool_versions.py --selftest: FAILED\n")
        sys.stderr.write("\n".join(failures) + "\n")
        sys.stderr.write("The comparator does not judge versions as claimed.\n")
        return EXIT_FAIL
    print("check_tool_versions.py --selftest: OK (all modes both ways, plus missing-tool).")
    return EXIT_OK


def main(argv: list[str]) -> int:
    """Parse arguments and run the selftest or the requested version checks.

    Args:
        argv: Process argument vector (``sys.argv``).

    Returns:
        The process exit code: EXIT_OK, EXIT_FAIL, or EXIT_CONFIG.
    """
    parser = argparse.ArgumentParser(
        description="Assert pinned host tools resolve to their pinned versions."
    )
    parser.add_argument("--selftest", action="store_true", help="prove the comparator both ways")
    parser.add_argument("--all", action="store_true", help="verify every pinned tool (default)")
    parser.add_argument(
        "--print-binary",
        metavar="FAMILY",
        help="print the exact major-pinned binary owned by FAMILY without executing it",
    )
    parser.add_argument("names", nargs="*", help="tool binary names to verify (default: all)")
    args = parser.parse_args(argv[1:])

    if args.selftest:
        return selftest()
    if args.print_binary is not None and (args.all or args.names):
        sys.stderr.write(
            "check_tool_versions.py: FATAL -- --print-binary cannot be combined "
            "with --all or tool names\n"
        )
        return EXIT_CONFIG

    try:
        specs = build_specs()
        if args.print_binary is not None:
            print(_family_binary(args.print_binary, specs))
            return EXIT_OK
        chosen = specs if (args.all or not args.names) else _select_specs(args.names, specs)
    except (FileNotFoundError, TypeError, ValueError) as exc:
        sys.stderr.write(f"check_tool_versions.py: FATAL -- {exc}\n")
        return EXIT_CONFIG
    return _run_checks(chosen)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
