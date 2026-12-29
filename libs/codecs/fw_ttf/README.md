# fw_ttf

First-party freestanding TrueType/OpenType (`sfnt` / `ttcf`) outline parser and
scanline rasterizer (`RA8FW-1609`), used by `fw_gfx`, `fw_fonts`, `ra8_sdfont`,
`fw_layout`, and e-reader packages in `bsikar/ra8-dap-ereader`. See [`libs/README.md`](../../README.md) for build/test
conventions.

## Features

- **Zero heap:** All outline decoding, Bezier flattening, and rasterization run
  in a caller-supplied bounded `[]u8` `Scratch` buffer.
- **SFNT & `cmap`:** Bounds-checked single SFNT and `ttcf` table directories;
  `cmap` Formats 12, 4, 0, 6, and 13.
- **Kerning & GPOS:** `kern` Format 0 and OpenType `GPOS` PairPos Format 1/2
  plus Extension LookupType 9.
- **Outlines & rasterization:** Short/long `loca`, simple and compound `glyf`
  contours with 2x2 affine transforms, analytical 8-bit antialiased area
  coverage, and 1-bit monochrome scanline rasterizers.
