# fw_pdf

Pure-Zig zero-heap PDF 1.7/2.0 and DjVu engine (`RA8FW-1760..1770`). See
[`libs/README.md`](../README.md) for build/test conventions and
[`docs/READER_FORMATS.md`](../../docs/READER_FORMATS.md) for reader pipeline
integration.

## Modules

- `src/types.zig` -- Shared errors, affine `Matrix`, `Rect`, `Color`, `BandCanvas`, fixed buffers.
- `src/lexer.zig`, `src/xref.zig` -- PDF 1.7/2.0 tokenizer, indirect objects, classic xref, XRef streams, `ObjStm`, incremental updates.
- `src/filters.zig`, `src/flate.zig`, `src/dct.zig`, `src/ccitt.zig` -- Flate (+ TIFF/PNG predictors), LZW, ASCII85/Hex, RunLength, baseline DCT/JPEG, CCITT G3/G4.
- `src/security.zig` -- Standard Security Handler (RC4-40/128, AES-128/256 CBC, R2..R6).
- `src/pages.zig`, `src/content.zig` -- Cycle-safe page tree, inherited boxes/rotate, outlines, graphics state stack, paths, clipping, XObjects.
- `src/font.zig`, `src/raster.zig`, `src/reading.zig` -- SFNT/Standard-14/CIDFont/CMaps, bounded-RAM grayscale `BandCanvas` rasterizer, auto-crop, 2-column zoom, text reflow.
- `src/djvu.zig` -- `AT&TFORM`/`DJVU`/`DJVM` parser, ZP-coder/BZZ, JB2 bilevel, and IW44 wavelet decoders.
