# `fw_pdf` — Pure-Zig Zero-Heap PDF 1.7/2.0 & DjVu Engine

Freestanding Cortex-M85 compatible PDF 1.7/2.0 and DjVu parser, stream filter
pipeline, security handler, content-stream interpreter, font/CMap subsystem,
bounded-RAM grayscale band rasterizer, smart reading tools, and DjVu decoder
(RA8FW-1760..1770).

## Modules

- `src/types.zig`: Shared errors, affine `Matrix`, `Rect`, `Color`, `BandCanvas`, fixed buffers.
- `src/lexer.zig` (RA8FW-1761): PDF 1.7/2.0 tokenizer, indirect object parser, strings/names/arrays/dicts/streams.
- `src/xref.zig` (RA8FW-1761): Classic xref tables, PDF 1.5 XRef streams, `ObjStm` compressed objects, incremental update chains.
- `src/filters.zig`, `src/flate.zig`, `src/dct.zig`, `src/ccitt.zig` (RA8FW-1762): FlateDecode + TIFF/PNG predictors, LZW, ASCII85, ASCIIHex, RunLength, baseline DCT/JPEG, CCITT Group 3/4.
- `src/security.zig` (RA8FW-1763): Standard Security Handler (RC4-40/128, AES-128/256 CBC, R2..R6 empty/user passwords).
- `src/pages.zig` (RA8FW-1764): Cycle-safe page tree walker, inherited MediaBox/CropBox/Rotate/Resources, outlines, Info/XMP metadata.
- `src/content.zig` (RA8FW-1765): Content-stream operator interpreter (graphics state stack, CTM, paths, clipping, text matrix, XObjects, inline images).
- `src/font.zig` (RA8FW-1766): TrueType/OpenType SFNT metrics, Standard-14 widths, Type1/CFF basic metrics, CIDFont, WinAnsi/MacRoman/PDFDoc/Differences, ToUnicode & CJK CMaps.
- `src/raster.zig` (RA8FW-1767): Bounded-RAM grayscale `BandCanvas`, cubic Bezier flattener, scanline non-zero/even-odd fill, stroke, clipping, image XObject blit.
- `src/reading.zig` (RA8FW-1768): Smart margin auto-crop, 2-column article gutter zoom, text-extraction reflow mode.
- `src/djvu.zig` (RA8FW-1770): Pure-Zig `AT&TFORM`/`DJVU`/`DJVM` container, ZP-coder/BZZ, JB2 bi-level and IW44 wavelet decoders.
- `tests/` (RA8FW-1769): Multi-page synthetic PDF builder, unit/conformance/adversarial suites, and Zig 0.17 `std.testing.fuzz` harnesses.

## Verification

```bash
cd libs/fw_pdf
zig build test -j1
zig build check-freestanding
zig fmt --check src tests build.zig
```
