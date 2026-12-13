# `ra8_zig_ttf`

First-party freestanding Zig 0.17.0 TrueType/OpenType (`sfnt`) outline parser
and glyph scanline rasterizer (YouTrack `RA8FW-1609`), built to retire
`stb_truetype` across `ra8_gfx`, `ra8_fonts`, `ra8_sdfont`, `reflow`, and `epub`.

## Features

- **Zero heap allocation / freestanding**: All outline decoding, Bezier
  flattening, and scanline rasterization run strictly inside a caller-supplied
  bounded `[]u8` scratch buffer (`Scratch`). Compiles cleanly for
  `thumb-freestanding-eabihf` (`cortex_m85`).
- **Bounds-checked SFNT parser**: Single SFNT fonts and TrueType Collections
  (`ttcf`), validating table directories and offsets (`head`, `hhea`, `hmtx`,
  `maxp`, `loca`, `glyf`, `cmap`, optional `kern`, `GPOS`, `OS/2`).
- **Character mapping (`cmap`)**: Format 12 (full Unicode), Format 4 (BMP),
  plus Format 0, 6, and 13 fallbacks.
- **Kerning**: `kern` Format 0 (Windows v0 & Apple v1) and OpenType `GPOS`
  `kern` feature `PairPos` Format 1 (pair sets), Format 2 (class pairs), and
  Extension Positioning (LookupType 9).
- **Outlines (`loca`/`glyf`)**: Short/long `loca`, simple contours with
  implicit on-curve midpoint reconstruction, and recursive compound glyphs with
  2x2 affine transforms and point-matching anchors.
- **Rasterization**: Adaptive quadratic Bezier flattening, exact analytical
  8-bit antialiased area-coverage scanline rasterizer, and crisp 1-bit
  monochrome scanline rasterizer (MSB-first / LSB-first).

## Build & Test

```bash
cd libs/ra8_zig_ttf
zig build test
zig build check-freestanding
```
