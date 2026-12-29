#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Provision a root-of-trust public key into libs/security/ra8_rot/src/rot.zig.

Rewrites the single ``root_public_key`` array initialiser in
``libs/security/ra8_rot/src/rot.zig`` from a snippet emitted by
``tools/ra8_dfu_tool`` (``scripts/ci/ra8_dfu_tool.sh keygen --pubkey-zig`` or
legacy ``--pubkey-c``).
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

_ARGC = 3
_ARRAY_RE = re.compile(
    r"const root_public_key = \[rot\.Size\.pubkey_bytes\]u8\{.*?\n\};",
    re.DOTALL,
)
_HEX_SUFFIX_RE = re.compile(r"(0x[0-9A-Fa-f]{2})[Uu]")


def patch(rot_zig: str, snippet_path: str) -> None:
    """Replace the root_public_key array in rot_zig with the snippet's bytes."""
    lines = Path(snippet_path).read_text(encoding="ascii").splitlines()
    body_lines = [
        _HEX_SUFFIX_RE.sub(r"\1", line) for line in lines if line.strip().startswith("0x")
    ]
    if not body_lines:
        sys.exit(f"no 0x.. byte lines found in {snippet_path}")
    body = "\n".join(body_lines)
    new_array = "const root_public_key = [rot.Size.pubkey_bytes]u8{\n" + body + "\n};"
    src = Path(rot_zig).read_text(encoding="ascii")
    patched, n = _ARRAY_RE.subn(new_array, src, count=1)
    if n != 1:
        sys.exit(f"expected exactly one root_public_key definition, found {n}")
    Path(rot_zig).write_text(patched, encoding="ascii")
    print(f"patched {rot_zig}")


def main(argv: list[str]) -> int:
    """CLI entry: patch(argv[1] = rot.zig, argv[2] = pubkey snippet)."""
    if len(argv) != _ARGC:
        sys.stderr.write(
            "usage: rot_patch_pubkey.py <libs/security/ra8_rot/src/rot.zig> <pubkey-snippet>\n"
        )
        return 2
    patch(argv[1], argv[2])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
