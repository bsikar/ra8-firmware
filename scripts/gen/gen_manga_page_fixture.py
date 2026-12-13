#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Bake the ereader_manga demo page fixture.

Emits examples/ek_ra8d2/hw_pending/ereader_manga/fixtures/mg_page.png: one large
8-bit grayscale PNG (bigger than the 1024x600 panel) whose content is a
deterministic tile grid -- each 256x256 tile is a distinct solid gray with a
black inner frame and a big blocky "CcRr" label -- so that panning the
viewport across the page visibly changes which labels are on screen. The page
is the source jof_produce() transcodes into a JOF atlas at boot;
it decodes to the same pixels on host, ra8_emulator and silicon, so the render
hash in the app banner is identical everywhere.

Solid tile blocks + sparse labels compress to a few KiB of PNG, which keeps
the baked .rodata blob small enough to sit in the 1 MB code MRAM alongside the
firmware.

Regenerate:
  python3 scripts/gen/gen_manga_page_fixture.py
"""

from __future__ import annotations

import struct
import zlib
from pathlib import Path

PAGE_W = 1536
PAGE_H = 2048
TILE = 256
COLS = PAGE_W // TILE
ROWS = PAGE_H // TILE

# Tile geometry + emit formatting (named so the arithmetic reads clearly).
FRAME_PX = 4
LABEL_SCALE = 8
BYTES_PER_ROW = 16

# 5x7 blocky font for the tile labels (only the glyphs the labels use).
FONT = {
    "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
    "3": ["11111", "00010", "00100", "00010", "00001", "10001", "01110"],
    "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
    "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
    "C": ["01110", "10001", "10000", "10000", "10000", "10001", "01110"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
}
GLYPH_W = 5
GLYPH_H = 7


def tile_gray(col: int, row: int) -> int:
    """Distinct, well-separated gray for tile (col, row)."""
    idx = (col * 3 + row * 5) % 12
    return 60 + idx * 16  # 60..236


class Page:
    """A flat 8-bit grayscale page the drawing helpers paint into."""

    def __init__(self) -> None:
        """Allocate the full page, zero-filled -- i.e. black until tiles are drawn.

        Every pixel is overwritten by ``build``, so the initial value is not
        load-bearing; it matters only if a caller draws tiles selectively.
        """
        self.px = bytearray(PAGE_W * PAGE_H)

    def draw_glyph(self, x0: int, y0: int, ch: str, scale: int, val: int) -> None:
        """Blit one scaled blocky glyph at (x0, y0) into the page."""
        rows = FONT.get(ch)
        if rows is None:
            return
        for gy in range(GLYPH_H):
            for gx in range(GLYPH_W):
                if rows[gy][gx] != "1":
                    continue
                for sy in range(scale):
                    for sx in range(scale):
                        x = x0 + gx * scale + sx
                        y = y0 + gy * scale + sy
                        if 0 <= x < PAGE_W and 0 <= y < PAGE_H:
                            self.px[y * PAGE_W + x] = val

    def draw_label(self, tx: int, ty: int, col: int, row: int) -> None:
        """Draw 'C<col>R<row>' centred in tile (tx,ty), black on the tile fill."""
        label = f"C{col}R{row}"
        text_w = len(label) * (GLYPH_W + 1) * LABEL_SCALE
        x0 = tx + (TILE - text_w) // 2
        y0 = ty + (TILE - GLYPH_H * LABEL_SCALE) // 2
        for i, ch in enumerate(label):
            gx0 = x0 + i * (GLYPH_W + 1) * LABEL_SCALE
            self.draw_glyph(gx0, y0, ch, LABEL_SCALE, 0)

    def draw_tile(self, col: int, row: int) -> None:
        """Fill one tile with its solid gray, a black frame, and its label."""
        tx = col * TILE
        ty = row * TILE
        g = tile_gray(col, row)
        for y in range(ty, ty + TILE):
            base = y * PAGE_W + tx
            for x in range(TILE):
                self.px[base + x] = g
        for t in range(FRAME_PX):
            for x in range(tx, tx + TILE):
                self.px[(ty + t) * PAGE_W + x] = 0
                self.px[(ty + TILE - 1 - t) * PAGE_W + x] = 0
            for y in range(ty, ty + TILE):
                self.px[y * PAGE_W + tx + t] = 0
                self.px[y * PAGE_W + tx + TILE - 1 - t] = 0
        self.draw_label(tx, ty, col, row)

    def build(self) -> bytearray:
        """Paint every tile and return the raw grayscale pixel buffer."""
        for row in range(ROWS):
            for col in range(COLS):
                self.draw_tile(col, row)
        return self.px


def png_chunk(tag: bytes, data: bytes) -> bytes:
    """Wrap one PNG chunk (length + tag + data + CRC-32)."""
    out = struct.pack(">I", len(data)) + tag + data
    crc = zlib.crc32(tag + data) & 0xFFFFFFFF
    return out + struct.pack(">I", crc)


def encode_png(px: bytes | bytearray) -> bytes:
    """8-bit grayscale PNG (color type 0), filter type 0 (None) on every row."""
    raw = bytearray()
    for y in range(PAGE_H):
        raw.append(0)
        raw.extend(px[y * PAGE_W : (y + 1) * PAGE_W])
    ihdr = struct.pack(">IIBBBBB", PAGE_W, PAGE_H, 8, 0, 0, 0, 0)
    idat = zlib.compress(bytes(raw), 9)
    return (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", ihdr)
        + png_chunk(b"IDAT", idat)
        + png_chunk(b"IEND", b"")
    )


def emit_png(png: bytes) -> tuple[Path, int]:
    """Write the generated raw PNG binary asset."""
    root = Path(__file__).resolve().parents[2]
    dst = (
        root
        / "examples"
        / "ek_ra8d2"
        / "hw_pending"
        / "ereader_manga"
        / "fixtures"
        / "mg_page.png"
    )
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_bytes(png)
    return dst, len(png)


def main() -> None:
    """Paint the page, encode it as PNG, and write the raw binary fixture."""
    px = Page().build()
    png = encode_png(px)
    dst, n = emit_png(png)
    print(f"wrote {dst} ({n} PNG bytes)")


if __name__ == "__main__":
    main()
