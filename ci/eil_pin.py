# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Single-source emulator pin reader from tools/eil_harness/build.zig.zon."""

from __future__ import annotations

import re
from pathlib import Path
from typing import NoReturn

_COMMIT_SHA_RE = re.compile(r"^[0-9a-fA-F]{40}$")
_EMU_BLOCK_RE = re.compile(r"\.ra8_emulator\s*=\s*\.\{(?P<body>.*?)\}", re.DOTALL)
_URL_RE = re.compile(r'\.url\s*=\s*"([^"]+)"')
_ARCHIVE_SHA_RE = re.compile(r"/archive/(?P<sha>[0-9a-fA-F]{40})\.tar\.gz$")


class PinError(ValueError):
    """Raised when the ra8-emulator dependency pin in build.zig.zon is invalid."""


def _fail(msg: str) -> NoReturn:
    raise PinError(msg)


def read_eil_harness_commit(repo_root: Path) -> str | None:
    """Extract the pinned ra8-emulator 40-hex commit SHA from tools/eil_harness/build.zig.zon."""
    zon_path = repo_root / "tools" / "eil_harness" / "build.zig.zon"
    if not zon_path.is_file():
        return None
    text = zon_path.read_text(encoding="utf-8")
    block_match = _EMU_BLOCK_RE.search(text)
    if block_match is None:
        _fail(f"{zon_path}: missing .ra8_emulator dependency block")
    url_match = _URL_RE.search(block_match.group("body"))
    if url_match is None:
        _fail(f"{zon_path}: .ra8_emulator block missing .url field")
    url = url_match.group(1)
    sha_match = _ARCHIVE_SHA_RE.search(url)
    if sha_match is None:
        _fail(f"{zon_path}: .ra8_emulator .url must pin a 40-hex archive SHA, got {url!r}")
    sha = sha_match.group("sha").lower()
    if not _COMMIT_SHA_RE.match(sha):
        _fail(f"{zon_path}: invalid emulator commit SHA {sha!r}")
    return sha
