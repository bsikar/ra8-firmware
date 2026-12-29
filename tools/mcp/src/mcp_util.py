# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Shared plumbing for the MCP server: subprocess capture, file reads, app discovery.

Everything here is deliberately dependency-free -- the server ships with zero
third-party packages so it runs against a bare ``python3`` -- and everything
that reaches the outside world is bounded: :data:`MAX_OUTPUT_CHARS` caps what a
runaway build log can hand back to a client, and :func:`run_command` always
carries a timeout.
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path
from shutil import which as _shutil_which

# Repo root = three parents up from this file (tools/mcp/src/<this>).
REPO_ROOT = Path(__file__).resolve().parents[3]
_RA8_DEV_APPS = ("/bin/bash", "-p", "scripts/dev/ra8_dev.sh", "apps")

# Upper bound on captured subprocess output returned to the client, so a
# runaway build log can never blow up the assistant's context window.
MAX_OUTPUT_CHARS = 12000


# ---------------------------------------------------------------------------
# Small shared helpers
# ---------------------------------------------------------------------------
def log(message: str) -> None:
    """Write a diagnostic line to stderr (never stdout, which is the wire)."""
    print(f"[ra8d2-mcp] {message}", file=sys.stderr, flush=True)


def truncate(text: str, limit: int = MAX_OUTPUT_CHARS) -> str:
    """Clamp ``text`` to ``limit`` characters, keeping the tail (most recent)."""
    if len(text) <= limit:
        return text
    head = "[... output truncated, showing the last bytes ...]\n"
    return head + text[-(limit - len(head)) :]


def run_command(argv: list[str], timeout: int) -> str:
    """Run ``argv`` from the repo root and return a formatted result block.

    The combined stdout+stderr is captured and truncated. The returned string
    leads with the exact command and its exit status so the assistant always
    sees whether the step actually succeeded.
    """
    pretty = " ".join(argv)
    try:
        proc = subprocess.run(  # noqa: S603  # trusted: fixed just/tool argv from internal registry
            argv,
            cwd=str(REPO_ROOT),
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout,
            check=False,
        )
    except FileNotFoundError as exc:
        return f"$ {pretty}\n[not run] executable not found: {exc}"
    except subprocess.TimeoutExpired:
        return f"$ {pretty}\n[timeout] exceeded {timeout}s and was killed"
    status = "ok" if proc.returncode == 0 else f"FAILED (exit {proc.returncode})"
    body = truncate(proc.stdout or "")
    return f"$ {pretty}\n[status] {status}\n\n{body}".rstrip() + "\n"


def read_text(path: Path, max_lines: int = 0) -> str:
    """Read a UTF-8 text file, optionally clamped to the first ``max_lines``."""
    text = path.read_text(encoding="utf-8", errors="replace")
    if max_lines > 0:
        lines = text.splitlines()
        if len(lines) > max_lines:
            kept = "\n".join(lines[:max_lines])
            return f"{kept}\n[... {len(lines) - max_lines} more lines ...]\n"
    return text


# ---------------------------------------------------------------------------
# Firmware app catalogue (queries the authoritative scripts/dev/ra8_dev.sh CLI)
# ---------------------------------------------------------------------------
def _run_ra8_dev_apps(*args: str) -> subprocess.CompletedProcess[str]:
    """Run ``scripts/dev/ra8_dev.sh apps <args...>`` from the repo root."""
    return subprocess.run(  # noqa: S603  # trusted: fixed repository launcher
        [*_RA8_DEV_APPS, *args],
        cwd=str(REPO_ROOT),
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=60,
        check=False,
    )


def _parse_app_row(line: str) -> dict[str, str] | None:
    """Parse one row of ``ra8_dev.sh apps list --all`` into MCP field names."""
    stripped = line.strip()
    if not stripped or stripped.startswith("=="):
        return None
    parts = stripped.split(None, 1)
    app_id = parts[0]
    description = parts[1].strip() if len(parts) > 1 else ""
    group_colons, sep, name = app_id.rpartition("::")
    if not sep:
        return None
    group = group_colons.replace("::", "/")
    rel_dir = f"{group}/{name}" if group.startswith("board/") else f"examples/{group}/{name}"
    toolchain = "zig-rust" if (REPO_ROOT / rel_dir / "Cargo.toml").is_file() else "zig-arm"
    return {
        "id": app_id,
        "name": name,
        "group": group,
        "dir": rel_dir,
        "description": description,
        "toolchain": toolchain,
    }


def discover_apps() -> list[dict[str, str]]:
    """Return every app from the authoritative catalogue without basename loss."""
    proc = _run_ra8_dev_apps("list", "--all")
    if proc.returncode != 0:
        msg = f"ra8_dev.sh apps list --all failed (exit {proc.returncode}): {proc.stderr.strip()}"
        raise RuntimeError(msg)
    apps: list[dict[str, str]] = []
    for line in proc.stdout.splitlines():
        record = _parse_app_row(line)
        if record is not None:
            apps.append(record)
    return apps


def require_app(name: str) -> dict[str, str]:
    """Resolve a firmware app name or raise ``ValueError`` if it is unknown.

    Validating against the discovered set keeps an arbitrary string from ever
    reaching ``just`` as a recipe argument, so a tool call cannot inject a
    foreign application name.
    """
    resolved_id = ""
    if name and not name.startswith("-"):
        proc = _run_ra8_dev_apps("id", name)
        if proc.returncode == 0:
            resolved_id = proc.stdout.strip()
    apps = discover_apps()
    if resolved_id:
        base_id = resolved_id.partition("@")[0]
        for candidate in apps:
            if candidate["id"] == base_id:
                if base_id == resolved_id:
                    return candidate
                return {**candidate, "id": resolved_id}
    sample = ", ".join(candidate["id"] for candidate in apps[:12])
    msg = f"unknown app '{name}'. Use the list_apps tool. Examples: {sample} ..."
    raise ValueError(msg)


def which(name: str) -> bool:
    """Return True if ``name`` resolves on PATH."""
    return _shutil_which(name) is not None
