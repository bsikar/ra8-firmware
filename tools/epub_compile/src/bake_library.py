#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Bake compiled .rabook files into raw binary assets and a Zig @embedFile module.

Each blob is stored as the chunked RBKC container tools/epub_compile emits --
still compressed. Cover thumbnails are pre-decoded and zlib-deflated into
``.thumb`` binary assets alongside ``bookNN.rabook``, and loaded in firmware
via Zig ``@embedFile`` inside ``library_data.zig``.

Usage:
    bake_library.py <out.zig> <rabook>|<title>|<author> [<rabook>|<title>|<author> ...]
"""

from __future__ import annotations

import struct
import sys
import zlib
from pathlib import Path

# Shelf thumbnail box -- MUST match k_sh_thumb_w / k_sh_thumb_h in sh_app.h.
THUMB_W = 130
THUMB_H = 195

# Sentinel value in the .rabook header meaning "no cover image present".
COVER_ABSENT = 0xFFFFFFFF
# Minimum number of argv entries: script, out.zig, at least one spec.
MIN_ARGV_COUNT = 3


def unwrap_container(data: bytes) -> bytes:
    """Inflate a chunked RBKC .rabook container back to its flat blob."""
    if data[:4] != b"RBKC":
        msg = "not an RBKC container"
        raise ValueError(msg)
    chunk_bytes, total, count, reserved = struct.unpack_from("<IQII", data, 4)
    if reserved != 0 or chunk_bytes == 0 or count != (total + chunk_bytes - 1) // chunk_bytes:
        msg = "malformed RBKC header"
        raise ValueError(msg)
    offsets = struct.unpack_from(f"<{count + 1}Q", data, 24)
    payload = 24 + 8 * (count + 1)
    blob = b"".join(
        zlib.decompress(data[payload + offsets[i] : payload + offsets[i + 1]]) for i in range(count)
    )
    if len(blob) != total:
        msg = "RBKC inflated size mismatch"
        raise ValueError(msg)
    return blob


def decode_cover_thumb(blob: bytes) -> tuple[bytes, int, int] | None:
    """Decode the book cover into a (deflated gray8 bytes, w, h) thumbnail, or None."""
    try:
        inflated = unwrap_container(blob)
    except ValueError:
        return None

    def u32(o: int) -> int:
        return struct.unpack_from("<I", inflated, o)[0]

    def u16(o: int) -> int:
        return struct.unpack_from("<H", inflated, o)[0]

    cover = u32(36)
    if cover == COVER_ABSENT:
        return None
    img = u32(76) + (cover * 24)
    src_w, src_h, fmt, data_off = u16(img + 4), u16(img + 6), inflated[img + 8], u32(img + 12)
    if fmt != 0 or src_w == 0 or src_h == 0:
        return None
    data = inflated[u32(88) + data_off :]
    fit_w = THUMB_W
    fit_h = (THUMB_W * src_h) // src_w
    if fit_h > THUMB_H:
        fit_h = THUMB_H
        fit_w = (THUMB_H * src_w) // src_h
    fit_w = max(1, fit_w)
    fit_h = max(1, fit_h)
    out = bytearray(fit_w * fit_h)
    for dy in range(fit_h):
        sy = (dy * src_h) // fit_h
        row = sy * src_w
        for dx in range(fit_w):
            flat = row + ((dx * src_w) // fit_w)
            byte = data[flat >> 1]
            nib = (byte & 0x0F) if (flat & 1) else (byte >> 4)
            out[(dy * fit_w) + dx] = (nib << 4) | nib
    return zlib.compress(bytes(out), 9), fit_w, fit_h


def _load_books(specs: list[str]) -> list[tuple[bytes, str, str, tuple[bytes, int, int] | None]]:
    books = []
    for spec in specs:
        path, title, author = spec.split("|")
        with Path(path).open("rb") as f:
            blob = f.read()
        books.append((blob, title, author, decode_cover_thumb(blob)))
    return books


def _emit_zig(
    out_dir: Path, books: list[tuple[bytes, str, str, tuple[bytes, int, int] | None]]
) -> str:
    lines = [
        "// SPDX-License-Identifier: MIT",
        "// Copyright (c) 2026 Brighton Sikarskie",
        "",
        "//! Baked shelf `.rabook` containers and deflated cover thumbnails loaded via",
        "//! `@embedFile`. `@generated` by `tools/epub_compile/src/bake_library.py`.",
        "",
        "pub const LibraryBook = extern struct {",
        "    blob: [*]const u8,",
        "    len: u32,",
        "    thumb: ?[*]const u8,",
        "    thumb_len: u32,",
        "    thumb_w: u16,",
        "    thumb_h: u16,",
        "    title: [*:0]const u8,",
        "    author: [*:0]const u8,",
        "};",
        "",
    ]
    embed_lines = []
    const_lines = []
    entries = []
    for i, (data, title, author, thumb) in enumerate(books):
        blob_file = f"book{i:02d}.rabook"
        (out_dir / blob_file).write_bytes(data)
        embed_lines.append(f'const blob{i:02d}_raw = @embedFile("{blob_file}");')
        const_lines.append(
            f"const k_lib_blob{i:02d}: [blob{i:02d}_raw.len]u8 align(4) = blob{i:02d}_raw.*;",
        )
        thumb_ptr, thumb_len, tw, th = "null", "0", 0, 0
        if thumb is not None:
            tbytes, tw, th = thumb
            thumb_file = f"thumb{i:02d}.thumb"
            (out_dir / thumb_file).write_bytes(tbytes)
            embed_lines.append(f'const thumb{i:02d}_raw = @embedFile("{thumb_file}");')
            const_lines.append(
                f"const k_lib_thumb{i:02d}: [thumb{i:02d}_raw.len]u8 align(4) = thumb{i:02d}_raw.*;"
            )
            thumb_ptr = f"&k_lib_thumb{i:02d}"
            thumb_len = f"@intCast(thumb{i:02d}_raw.len)"
        t = title.replace('"', '\\"')
        a = author.replace('"', '\\"')
        entries.append(
            "\n".join(
                [
                    "    .{",
                    f"        .blob = &k_lib_blob{i:02d},",
                    f"        .len = @intCast(blob{i:02d}_raw.len),",
                    f"        .thumb = {thumb_ptr},",
                    f"        .thumb_len = {thumb_len},",
                    f"        .thumb_w = {tw},",
                    f"        .thumb_h = {th},",
                    f'        .title = "{t}",',
                    f'        .author = "{a}",',
                    "    },",
                ]
            )
        )

    lines.extend(embed_lines)
    lines.append("")
    lines.extend(const_lines)
    lines.append("")
    lines.append(f"pub export const k_library_count: u16 = {len(books)};")
    lines.append("")
    lines.append(f"pub export const k_library = [{len(books)}]LibraryBook{{")
    lines.extend(entries)
    lines.append("};")
    lines.append("")
    return "\n".join(lines)


def main(argv: list[str]) -> int:
    """Bake compiled .rabook inputs and cover thumbnails into a Zig library module."""
    if len(argv) < MIN_ARGV_COUNT:
        sys.stderr.write("usage: bake_library.py <out.zig> <rabook>|<title>|<author> ...\n")
        return 2
    out_path = Path(argv[1])
    out_path.parent.mkdir(parents=True, exist_ok=True)
    books = _load_books(argv[2:])
    out_path.write_text(_emit_zig(out_path.parent, books), encoding="utf-8")
    sys.stderr.write(
        f"bake_library: wrote {out_path} ({len(books)} books, "
        f"{sum(len(d) for d, _, _, _ in books)} blob bytes + thumbnails)\n"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
