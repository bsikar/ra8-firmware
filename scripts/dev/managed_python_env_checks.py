#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Host managed-environment consumer contracts and hostile QA fixtures."""

from __future__ import annotations

import json
import os
import re
import shutil
import tempfile
from collections.abc import Callable
from dataclasses import dataclass
from pathlib import Path
from typing import NoReturn, Protocol


class CommandResultLike(Protocol):
    """Describe captured process fields used by the consumer runtime audit."""

    returncode: int


class CommandRunner(Protocol):
    """Describe the authority's absolute-command runner."""

    def __call__(
        self, arguments: list[str], environment: dict[str, str], timeout_seconds: int
    ) -> CommandResultLike:
        """Run one command and return its status."""


@dataclass(frozen=True)
class FilesystemHarness:
    """Provide the production authority operations used by hostile fixtures."""

    refresh: Callable[[], object]
    reject_environment: Callable[[str, Path, str], None]
    make_environment: Callable[[str], Path]
    cache_key: Callable[[str], str]
    fail: Callable[[str], NoReturn]
    receipt_name: str
    receipt_mode: int


def rewrite_receipt(
    environment: Path, update: dict[str, object], receipt_name: str, receipt_mode: int
) -> None:
    """Replace a selftest receipt while preserving its required final mode."""
    receipt = environment / receipt_name
    payload = json.loads(receipt.read_text(encoding="ascii"))
    payload.update(update)
    receipt.chmod(0o600)
    receipt.write_text(
        json.dumps(payload, sort_keys=True, indent=2, ensure_ascii=True) + "\n",
        encoding="ascii",
    )
    receipt.chmod(receipt_mode)


def _contracts() -> tuple[tuple[str, str], ...]:
    """Return every exact authority invocation each consumer must own once."""
    return (
        (
            "setup_python.sh",
            '/usr/bin/python3 -I "$MANAGED_ENV_AUTHORITY" verify --env "$selected_venv" '
            '--pyproject "$PYPROJECT" --lock "$LOCKFILE" --group ci --print-bin',
        ),
    )


def consumer_findings(root: Path) -> list[str]:
    """Return source-contract drift between all managed-environment consumers."""
    paths: dict[str, Path] = {}
    setup_path = root / "scripts/dev/setup_python.sh"  # PATHREF-OK: cross-repo
    if setup_path.is_file():
        paths["setup_python.sh"] = setup_path
    sources = {label: path.read_text(encoding="ascii") for label, path in paths.items()}
    flattened = {
        label: " ".join(content.replace("\\\n", " ").split()) for label, content in sources.items()
    }
    findings = [
        f"{label} is missing the exact authenticated managed-environment invocation"
        for label, invocation in _contracts()
        if label in flattened and flattened[label].count(invocation) != 1
    ]
    weak_patterns = (
        r"RA8_TOOL_VENV[^\n]{0,160}bin/python3[^\n]{0,40}-x",
        r"\[\[?\s+-x\s+[^\n]*RA8_TOOL_VENV",
    )
    if "setup_python.sh" in sources:
        findings.extend(
            "setup_python.sh still accepts an executable-only managed environment"
            for pattern in weak_patterns
            if re.search(pattern, sources["setup_python.sh"])
        )
    return findings


def consumer_runtime_findings(root: Path, run_command: CommandRunner) -> list[str]:
    """Drive direct setup and real root-Just evaluation in both directions."""
    setup = root / "scripts/dev/setup_python.sh"  # PATHREF-OK: cross-repo
    if not setup.is_file():
        return []
    findings: list[str] = []
    with tempfile.TemporaryDirectory(prefix="ra8-managed-forged-") as tmp:
        forged = Path(tmp) / "managed"
        (forged / "bin").mkdir(parents=True)
        shutil.copy2("/bin/true", forged / "bin/python3")
        base_env = os.environ.copy()
        base_env.update({"BASH_ENV": "/dev/null", "ENV": "/dev/null", "PATH": "/usr/bin:/bin"})
        base_env.pop("PYTHONHOME", None)
        base_env.pop("PYTHONPATH", None)
        normal_env = dict(base_env)
        normal_env["RA8_TOOL_VENV"] = ""
        normal = run_command(["/bin/bash", "-p", str(setup), "--print-path"], normal_env, 30)
        if normal.returncode != 0:
            findings.append("setup_python.sh rejects the native no-managed-environment path")
        hostile_env = dict(base_env)
        hostile_env["RA8_TOOL_VENV"] = str(forged)
        hostile = run_command(["/bin/bash", "-p", str(setup), "--print-path"], hostile_env, 30)
        if hostile.returncode == 0:
            findings.append("setup_python.sh accepted an arbitrary executable managed environment")
        just = shutil.which("just", path="/usr/local/bin:/usr/bin:/opt/homebrew/bin")
        if just is None:
            findings.append("cannot exercise the real root Justfile because just is missing")
        else:
            command = [just, "--justfile", str(root / "justfile"), "--evaluate", "PATH"]
            if run_command(command, normal_env, 30).returncode != 0:
                findings.append("real root Just evaluation rejects the native environment")
            if run_command(command, hostile_env, 30).returncode == 0:
                findings.append("real root Just evaluation accepted a forged managed environment")
    return findings


def consumer_contract_selftest() -> list[str]:
    """Return failures from positive and hostile static-consumer fixtures."""
    with tempfile.TemporaryDirectory(prefix="ra8-managed-consumers-") as tmp:
        root = Path(tmp)
        paths = {
            "setup_python.sh": "scripts/dev/setup_python.sh",  # PATHREF-OK: cross-repo
        }
        grouped = {label: [] for label in paths}
        for label, invocation in _contracts():
            grouped[label].append(invocation)
        for label, relative in paths.items():
            path = root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("\n".join(grouped[label]) + "\n", encoding="ascii")
        findings = consumer_findings(root)
        setup_file = root / "scripts/dev/setup_python.sh"  # PATHREF-OK: cross-repo
        setup_file.write_text('[[ -x "$RA8_TOOL_VENV/bin/python3" ]]\n', encoding="ascii")
        if not consumer_findings(root):
            findings.append("consumer selftest missed an executable-only managed environment")
        setup_file.write_text("#!/bin/bash\nexit 0\n", encoding="ascii")
        if not consumer_findings(root):
            findings.append("consumer selftest missed a deleted authority invocation")
        setup_file.write_text("\n".join(grouped["setup_python.sh"]) + "\n", encoding="ascii")
        return findings


def nested_tree_selftest(environment: Path, harness: FilesystemHarness) -> None:
    """Reject writable or changed package and command bytes below trusted roots."""
    site_packages = next(environment.glob("lib/python*/site-packages"))
    package_file = site_packages / "ra8_managed_env_selftest.py"
    command_file = environment / "bin/ra8-managed-env-selftest"
    package_file.write_text("VALUE = 1\n", encoding="ascii")
    command_file.write_text("#!/bin/sh\nexit 0\n", encoding="ascii")
    command_file.chmod(0o755)
    harness.refresh()
    package_file.chmod(0o666)
    harness.reject_environment("a group/other-writable nested package file", environment, "ci")
    package_file.chmod(0o644)
    site_packages.chmod(0o775)
    harness.reject_environment("a group-writable nested package directory", environment, "ci")
    site_packages.chmod(0o755)
    command_file.chmod(0o775)
    harness.reject_environment("a group-writable managed command", environment, "ci")
    command_file.chmod(0o755)
    package_file.write_text("VALUE = 2\n", encoding="ascii")
    harness.reject_environment(
        "changed nested package bytes with unchanged distribution metadata", environment, "ci"
    )


def stale_receipt_selftest(
    root: Path,
    environment: Path,
    pyproject: Path,
    lockfile: Path,
    harness: FilesystemHarness,
) -> None:
    """Exercise lock, group, copied-receipt, and symlink-root rejection."""
    stale_lock = lockfile.read_text(encoding="ascii")
    lockfile.write_text("version = 2\n", encoding="ascii")
    harness.reject_environment("a receipt stale against uv.lock", environment, "ci")
    lockfile.write_text(stale_lock, encoding="ascii")
    stale_project = pyproject.read_text(encoding="ascii")
    pyproject.write_text("[dependency-groups]\nci=['stale']\n", encoding="ascii")
    harness.reject_environment("a receipt stale against pyproject.toml", environment, "ci")
    pyproject.write_text(stale_project, encoding="ascii")
    harness.reject_environment("the wrong dependency group", environment, "dev")
    arbitrary = harness.make_environment("arbitrary")
    harness.reject_environment(
        "an arbitrary executable environment without a receipt", arbitrary, "ci"
    )
    copied = harness.make_environment("copied")
    shutil.copy2(environment / harness.receipt_name, copied / harness.receipt_name)
    harness.reject_environment("a copied receipt at another path", copied, "ci")
    alias = root / "managed-link"
    alias.symlink_to(environment, target_is_directory=True)
    harness.reject_environment("a symlinked environment root", alias, "ci")


def cache_key_selftest(
    environment: Path, pyproject: Path, lockfile: Path, harness: FilesystemHarness
) -> None:
    """Prove every source and receipt mutation invalidates the warm key."""
    key = harness.cache_key("ci")
    for label, path in (("pyproject.toml", pyproject), ("uv.lock", lockfile)):
        original = path.read_bytes()
        path.write_bytes(original + b"\n")
        if key == harness.cache_key("ci"):
            harness.fail(f"selftest cache key ignored changed {label} bytes")
        path.write_bytes(original)
    if key == harness.cache_key("dev"):
        harness.fail("selftest cache key ignored the dependency group")
    receipt = environment / harness.receipt_name
    receipt_bytes = receipt.read_bytes()
    receipt.chmod(0o600)
    receipt.write_bytes(receipt_bytes + b" ")
    receipt.chmod(harness.receipt_mode)
    if key == harness.cache_key("ci"):
        harness.fail("selftest cache key ignored changed receipt bytes")
    receipt.chmod(0o600)
    receipt.write_bytes(receipt_bytes)
    receipt.chmod(harness.receipt_mode)
