#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Regenerate the committed .xz fixtures for unarch XZ decoder tests.

Writes raw .xz binary assets under
``apps/shared_libs/unarch/tests/fixtures/`` so Zig's ``@embedFile`` embeds them
directly without generated C byte-array headers.

The fixture set covers every supported check mode and error path:

* ``crc64_4k.xz`` -- 4 KiB LCG stream with CRC-64 integrity check.
* ``crc32.xz``    -- short ASCII stream with CRC-32 integrity check.
* ``sha256.xz``   -- SHA-256 integrity stream (rejected on target).
* ``bigdict.xz``  -- 8 MiB dictionary header (rejected on scratch budget).
* ``bomb_1m.xz``  -- 1 MiB zero stream (exercises expansion budget caps).
* ``cbt.tar.xz``  -- two-page USTAR archive wrapped in XZ for comic_cbt.
"""

from __future__ import annotations

import io
import lzma
import tarfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
FIXTURES_DIR = REPO_ROOT / "apps" / "shared_libs" / "unarch" / "tests" / "fixtures"

LCG_SEED = 0x12345678
"""Seed of the payload LCG; the unarch XZ test re-derives the
payload with the same constants to verify decoded bytes."""

LCG_MUL = 1103515245
LCG_ADD = 12345


def lcg_bytes(n: int, seed: int = LCG_SEED) -> bytes:
    """The C-reproducible pseudo-random payload generator."""
    out = bytearray()
    s = seed
    for _ in range(n):
        s = (LCG_MUL * s + LCG_ADD) & 0xFFFFFFFF
        out.append((s >> 16) & 0xFF)
    return bytes(out)


def xz(payload: bytes, check: int, dict_size: int) -> bytes:
    """One .xz stream with an explicit check type and LZMA2 dictionary."""
    filters = [{"id": lzma.FILTER_LZMA2, "preset": 6, "dict_size": dict_size}]
    return lzma.compress(payload, format=lzma.FORMAT_XZ, check=check, filters=filters)


def cbt_tar() -> bytes:
    """A deterministic two-page ustar comic (the .tar.xz fixture core)."""
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w", format=tarfile.USTAR_FORMAT) as tf:
        for name, payload in (
            (b"page2.png", b"PAGE-TWO"),
            (b"page1.png", b"PAGE-ONE"),
        ):
            info = tarfile.TarInfo(name.decode("ascii"))
            info.size = len(payload)
            info.mtime = 0
            tf.addfile(info, io.BytesIO(payload))
    return buf.getvalue()


def main() -> int:
    """Emit raw .xz binary fixtures covering each supported integrity check."""
    small = b"hello xz stream, bounded and fail-closed\n" * 8
    dict_64k = 1 << 16
    dict_8m = 1 << 23

    FIXTURES_DIR.mkdir(parents=True, exist_ok=True)
    outputs = [
        ("crc64_4k.xz", xz(lcg_bytes(4096), lzma.CHECK_CRC64, dict_64k)),
        ("crc32.xz", xz(small, lzma.CHECK_CRC32, dict_64k)),
        ("sha256.xz", xz(small, lzma.CHECK_SHA256, dict_64k)),
        ("bigdict.xz", xz(small, lzma.CHECK_CRC64, dict_8m)),
        ("bomb_1m.xz", xz(b"\x00" * (1 << 20), lzma.CHECK_CRC64, dict_64k)),
        ("cbt.tar.xz", xz(cbt_tar(), lzma.CHECK_CRC64, dict_64k)),
    ]
    for filename, payload in outputs:
        dst = FIXTURES_DIR / filename
        dst.write_bytes(payload)
        print(f"wrote {dst} ({len(payload)} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
