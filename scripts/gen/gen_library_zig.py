#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Generate library_data.zig and raw .bin blobs from inc/library.h at build time."""

from __future__ import annotations

import re
import sys
from pathlib import Path

_EXPECTED_ARGC = 3
_LEGACY_BOOK_FIELD_COUNT = 7
_BOOK_FIELD_COUNT = 8


class LibraryHeaderError(ValueError):
    """Raised when a library_book_t entry in library.h has an unexpected shape."""


def parse_arrays(text: str) -> dict[str, bytes]:
    """Extract all static const uint8_t byte arrays declared in a C header."""
    arrays: dict[str, bytes] = {}
    pat = re.compile(
        r"static\s+const\s+uint8_t\s+(\w+)\s*\[[^\]]*\]\s*=\s*\{(.*?)\}\s*;",
        re.DOTALL,
    )
    for m in pat.finditer(text):
        name = m.group(1)
        body = re.sub(r"//.*", "", m.group(2))
        body = re.sub(r"/\*.*?\*/", "", body, flags=re.DOTALL)
        tokens = re.findall(r"(?:0x[0-9a-fA-F]+|\d+)[uUlL]*", body)
        vals = [int(tok.rstrip("uUlL"), 0) for tok in tokens]
        arrays[name] = bytes(vals)
    return arrays


def strip_c_comments(s: str) -> str:
    """Strip C block comments and C++ line comments from header text."""
    s = re.sub(r"/\*.*?\*/", "", s, flags=re.DOTALL)
    return re.sub(r"//.*", "", s)


def split_top_entries(body: str) -> list[str]:
    """Split top-level brace-delimited initializer entries while ignoring quoted strings."""
    entries: list[str] = []
    depth = 0
    start = -1
    in_str = False
    esc = False
    for i, ch in enumerate(body):
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
            continue
        if ch == '"':
            in_str = True
        elif ch == "{":
            if depth == 0:
                start = i + 1
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0 and start >= 0:
                entries.append(body[start:i])
                start = -1
    return entries


def split_fields(entry: str) -> list[str]:
    """Split a single initializer body on top-level commas, preserving string literals."""
    fields: list[str] = []
    cur: list[str] = []
    in_str = False
    esc = False
    for ch in entry:
        if in_str:
            cur.append(ch)
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == '"':
                in_str = False
            continue
        if ch == '"':
            in_str = True
            cur.append(ch)
        elif ch == ",":
            tok = "".join(cur).strip()
            if tok:
                fields.append(tok)
            cur = []
        else:
            cur.append(ch)
    tok = "".join(cur).strip()
    if tok:
        fields.append(tok)
    return fields


def zig_byte_ptr(sym: str, arrays: dict[str, bytes]) -> str:
    """Map a C byte-array symbol reference to a Zig optional pointer expression."""
    if sym in ("NULL", "nullptr", "0"):
        return "null"
    if sym not in arrays or len(arrays[sym]) == 0:
        return "null"
    return f"&blob_{sym}"


def main(argv: list[str] | None = None) -> int:
    """Parse a legacy library.h header and emit library_data.zig plus .bin blobs."""
    args = sys.argv if argv is None else argv
    if len(args) != _EXPECTED_ARGC:
        print("usage: gen_library_zig.py <library.h> <out_dir>", file=sys.stderr)
        return 2
    hdr_path = Path(args[1])
    out_dir = Path(args[2])
    out_dir.mkdir(parents=True, exist_ok=True)
    text = hdr_path.read_text(encoding="utf-8")

    arrays = parse_arrays(text)
    for name, data in arrays.items():
        if len(data) > 0:
            (out_dir / f"{name}.bin").write_bytes(data)

    m = re.search(
        r"static\s+const\s+library_book_t\s+k_library\s*\[[^\]]*\]\s*=\s*\{(.*?)\}\s*;",
        text,
        re.DOTALL,
    )
    entries = split_top_entries(strip_c_comments(m.group(1))) if m else []

    lines: list[str] = [
        "// Generated from inc/library.h at build time.",
        "pub const LibraryBook = extern struct {",
        "    blob: ?[*]const u8,",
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

    used_syms: set[str] = set()
    parsed: list[tuple[str, str, str, str, str, str, str, str]] = []
    for raw in entries:
        f = split_fields(raw)
        if len(f) == _LEGACY_BOOK_FIELD_COUNT:
            blob_s, len_s, thumb_s, tw_s, th_s, title_s, author_s = f
            tlen_s = f"{len(arrays.get(thumb_s, b''))}U"
        elif len(f) == _BOOK_FIELD_COUNT:
            blob_s, len_s, thumb_s, tlen_s, tw_s, th_s, title_s, author_s = f
        else:
            msg = f"Unexpected library_book_t field count {len(f)}: {f}"
            raise LibraryHeaderError(msg)
        for sym in (blob_s, thumb_s):
            if sym in arrays and len(arrays[sym]) > 0:
                used_syms.add(sym)
        parsed.append(
            (
                blob_s,
                len_s.rstrip("uUlL"),
                thumb_s,
                tlen_s.rstrip("uUlL"),
                tw_s.rstrip("uUlL"),
                th_s.rstrip("uUlL"),
                title_s,
                author_s,
            )
        )

    lines.extend(
        f'const blob_{sym}: [{len(arrays[sym])}]u8 align(4) = @embedFile("{sym}.bin").*;'
        for sym in sorted(used_syms)
    )
    lines.append("")
    lines.append(f"const g_library: [{len(parsed)}]LibraryBook = .{{")
    for blob_s, len_v, thumb_s, tlen_v, tw_v, th_v, title_s, author_s in parsed:
        bp = zig_byte_ptr(blob_s, arrays)
        tp = zig_byte_ptr(thumb_s, arrays)
        lines.append(
            f"    .{{ .blob = {bp}, .len = {len_v}, .thumb = {tp}, .thumb_len = {tlen_v}, "
            f".thumb_w = {tw_v}, .thumb_h = {th_v}, .title = {title_s}, .author = {author_s} }},"
        )
    lines.extend(
        [
            "};",
            "",
            "export fn sh_library_count() callconv(.c) u16 {",
            f"    return {len(parsed)};",
            "}",
            "",
            "export fn sh_library_get(idx: u16) callconv(.c) ?*const LibraryBook {",
            "    if (idx >= g_library.len) return null;",
            "    return &g_library[idx];",
            "}",
            "",
        ]
    )
    (out_dir / "library_data.zig").write_text("\n".join(lines), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
