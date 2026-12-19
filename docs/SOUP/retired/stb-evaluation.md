> **Status: RETIRED (RA8FW-1639)** -- Upstream SOUP removed from `build.zig.zon` / `apps/shared_libs/third_party/` and replaced by first-party `fw_imgdec + fw_ttf`.

# SOUP Evaluation: `stb_image` and `stb_truetype` vs `fw_imgdec` and `fw_gfx`

- **Date**: 2026-12-12
- **Status**: **Retain both components** (runtime replacement deferred; bounded header-inclusion cleanup executed)
- **Component**: `apps/shared_libs/third_party/stb/` (`stb_image.h` v2.30, 7,988 lines; `stb_truetype.h` v1.26 + local bounds patch, 5,335 lines; first-party single TUs `stb_image_impl.c` 66 lines and `stb_truetype_impl.c` 43 lines; 13,432 lines total; upstream commit pin `31c1ad37456438565541f4919958214b6e762fb4`)
- **Qualification record**: [stb.md](stb.md)

## Context

As part of the SOUP reduction review, `apps/shared_libs/third_party/stb/` was evaluated to determine whether `stb_image` and `stb_truetype` overlap with first-party Zig implementations in `libs/fw_imgdec` and `libs/fw_gfx` closely enough to be retired or partially replaced.

## Complete Consumer and Build Inventory

### `stb_image` consumers and build references

- **First-party decoder adapter & allocator hooks**:
  - `apps/shared_libs/fw_reflow/src/ra8_img_imgdec.zig` (`ra8_img_imgdec_bind`): wraps `stbi_load_from_memory`, `stbi_failure_reason`, and `stbi_image_free` as an `fw_imgdec` backend advertising `k_ra8_imgdec_format_png | k_ra8_imgdec_format_gif | k_ra8_imgdec_format_bmp` into `grey8`, `rgb888`, and `rgba8888`.
  - `libs/fw_imgdec/src/ra8_img_arena.zig` (`ra8_img_arena_malloc` / `free` / `realloc_sized`): global bump-arena hooks wired into `stb_image_impl.c`.
- **Shared library runtime consumers**:
  - `apps/shared_libs/fw_reflow/src/reflow_image.zig` (`fw_imgdec_mux`: `fw_jpeg_imgdec_bind` -> `fw_webp_imgdec_bind` -> `ra8_img_imgdec_bind`).
  - `apps/shared_libs/fw_rabook_compile/src/fw_rabook_raster.c` (`fw_imgdec_mux`: `fw_jpeg_imgdec_bind` -> `fw_webp_imgdec_bind` -> `ra8_img_imgdec_bind`).
  - `apps/shared_libs/fw_rabook_compile/src/fw_rabook_pipeline.c` (`internal_transcode_image` calls `stbi_load_from_memory` directly when `RA8_RABOOK_NO_RASTER` is not defined).
  - `apps/shared_libs/fw_comic/src/comic_tiles.c` (`fw_imgdec_mux` + `ra8_img_imgdec_bind`).
- **Firmware apps, host tools, and host parity**:
  - `apps/board/stand_alone/ereader/app.zon` (uses `stb_image_impl.c`).
  - `examples/ek_ra8d2/` raster and e-reader examples (`ereader_image`, `ereader_jpeg`, `ereader_imgfmt`, `ereader_cover`, `ereader_shelf`, `import_reader`, `reflow_content`) via `tests/zig_build_graph/middleware_soup.zig` (`LIBS reflow` / `rabook_compile`). `compile_on_m33` compiles with `-DRA8_RABOOK_NO_RASTER` and links no `stb_image`.
  - `tools/rabook_imagepack/build.zig` (links `reflow` `stb_image` artifact via `fw_fmt` / `rabook_compile`).
  - `tools/rabook_viewer/build.zig` (links `reflow` `stb_image` artifact).
  - `tools/epub_compile/src/{gray4_kernel.py,rabook_blob.py}` (mirrors `stbi__compute_y` `(77*R + 150*G + 29*B) >> 8` and `stbi__convert_16_to_8` for host-device byte-parity).
- **Tests and fuzzers**:
  - `apps/shared_libs/fw_jof/tests/src/test_jof_produce.c` (host decode cross-check oracle), `apps/shared_libs/fw_comic/tests/inc/comic_fixture.h` (PNG fixture decode check), `apps/shared_libs/fw_rabook_compile/tests/src/test_ra8_rabook_color_parity.c`, `tests/graphics/src/{test_ra8_img_imgdec.c,test_ra8_img_arena_mcdc.c}`, `tests/fuzz/src/fuzz_ra8_stb_image.c`.

### `stb_truetype` consumers and build references

- **Shared library runtime consumers**:
  - `apps/shared_libs/fw_reflow/src/{reflow_layout,reflow_layout_driver,reflow_shape,reflow_render,reflow_render_face}.zig` and `src/reflow_layout_internal.h` (TrueType/CFF font init, `cmap` glyph lookup, pixel-height scaling, horizontal/vertical metrics, bounding boxes, and alpha-8 outline rasterization).
  - `apps/shared_libs/fw_epub/src/epub_chapter_abi.zig` (`internal_font_init` and `internal_render_into`).
  - `libs/fw_imgdec/src/{ra8_stbtt_alloc.zig,ra8_stbtt_guard.zig}` (96 KiB `.sdram_data` scratch arena hooks and `ra8_stbtt_sfnt_dir_in_bounds` validator).
- **Firmware apps and host tools**:
  - `apps/board/stand_alone/ereader/app.zon` (uses `stb_truetype_impl.c` with `ra8_stbtt_alloc`).
  - `examples/ek_ra8d2/` e-reader/reflow/epub examples via `tests/zig_build_graph/{cross_sources,vendored_soup}.zig`.
  - `apps/shared_libs/fw_rabook_import/build.zig` and `tools/rabook_viewer/build.zig` (link `reflow` `stb_truetype` / `stb_truetype_arena` artifacts).
- **Tests and fuzzers**:
  - `apps/shared_libs/fw_epub/tests/src/test_epub_chapter_cov.c`, `apps/shared_libs/fw_reflow/tests/{reflow_shaping_test,reflow_render_face_test}.zig`, `tests/graphics/src/test_ra8_stbtt_guard.c`, `tools/rabook_viewer/tests/src/test_viewer_portable_arena.c`, `tests/fuzz/src/fuzz_ra8_stbtt.c`.
- **Shared Zig build definitions**:
  - `apps/shared_libs/fw_reflow/build.zig` exports `stb_truetype`, `stb_truetype_arena`, `stb_image`, and `stb_include`.
  - `tests/zig_host/{core_hal,paths,fuzz_tests}.zig`, and `tests/fixtures/epub/run_probe.sh`.

## Evaluation 1: `stb_image` vs `libs/fw_imgdec` (and First-Party Decoders)

1. **`libs/fw_imgdec` is a seam, not a pixel decoder.** `libs/fw_imgdec` provides container magic sniffing (`fw_imgdec_sniff`), geometry header probing (`fw_imgdec_dims`), capability validation (`fw_imgdec_decode`), priority mux routing (`fw_imgdec_mux_decode`), and scratch/arena utilities. It contains zero raster pixel decoders.
2. **Coverage of first-party in-tree pixel decoders:**
   - **Baseline JPEG (`libs/fw_jpeg`)**: Decodes 8-bit sequential DCT `Y` and `YCbCr` (`4:2:0`, `4:4:4`) to `rgb888` (`fw_jpeg_imgdec_bind`). It does not decode progressive, lossless, or 12-bit JPEGs, and does not emit `grey8` directly.
   - **Streaming PNG (`apps/shared_libs/fw_jof/src/jof_abi.zig`)**: `priv_jof_png_rows` decodes 8-bit non-interlaced PNGs (color types 0, 2, 3, 4, 6) over `miniz` `tinfl`, but is private to `jof`, rejects 1/2/4/16-bit depths and Adam7 interlacing, and exposes no `fw_imgdec` backend.
   - **WebP (`apps/shared_libs/fw_webp`)**: Wraps vendored `libwebp` (`fw_webp_imgdec_bind`).
3. **Unique formats still served only by `stb_image`:**
   - **PNG** (`k_ra8_imgdec_format_png`): `ra8_img_imgdec` is the sole bindable PNG decoder in the tree (including 1/2/4/16-bit and interlaced PNGs).
   - **GIF and BMP** (`k_ra8_imgdec_format_gif`, `k_ra8_imgdec_format_bmp`): No first-party GIF or BMP decoder exists; both formats are silicon-validated by `examples/ek_ra8d2/hw_validated/hil/ereader_imgfmt`.
   - **Direct `grey8` EPUB cover/manifest path**: `fw_rabook_pipeline.c` calls `stbi_load_from_memory(..., k_stbi_grey)` directly without an intermediate full-frame `rgb888` buffer (which `fw_jpeg_imgdec_bind` would require).

**Conclusion (`stb_image`)**: **Retain and defer removal.** Removal requires:
1. Creating a standalone `libs/ra8_png` `fw_imgdec` backend (supporting required PNG bit depths and interlacing, or formally scoping supported PNG profiles) over `std.compress.flate` / `fw_compress`,
2. Implementing first-party Zig GIF/BMP decoders or formally retiring GIF/BMP support (and updating `ereader_imgfmt`),
3. Migrating `fw_rabook_pipeline.c` onto `fw_imgdec_mux` (with `grey8` support or scratch budgeting) and replacing test-oracle `stb_image.h` calls in `test_jof_produce.c` and `comic_fixture.h`.

## Evaluation 2: `stb_truetype` vs `libs/fw_gfx`

1. **`libs/fw_gfx` is a fixed-bitmap and pre-baked-atlas framebuffer renderer.** Its text path (`libs/fw_gfx/src/internal/text.zig`) renders only:
   - `font_8x16.zig` (`fw_gfx_font_8x16`, 95 printable ASCII glyphs, 8x16 monochrome),
   - `font_literata.zig` (`literata_atlas.bin`, pre-generated static 2-bit Latin-1 atlas), and
   - `font_display.zig` (`display_atlases/*.bin`, pre-generated static 38/68/120 px UI chrome/clock/title atlases).
   `libs/fw_gfx` contains zero `sfnt` binary table parsing (`cmap`, `head`, `hhea`, `hmtx`, `loca`, `glyf`, `CFF`), zero dynamic codepoint/glyph-ID metric queries, and zero runtime Bezier outline flattening/rasterization at arbitrary pixel sizes.
2. **Runtime font requirements in `reflow` and `epub`:** E-reader text layout (`apps/shared_libs/fw_reflow`) and EPUB chapter rendering (`apps/shared_libs/fw_epub`) parse arbitrary `.ttf`/`.otf` blobs loaded at runtime from SD storage (`libs/ra8_sdfont`) or EPUB `@font-face` entries, using `stbtt_*` guarded by `ra8_stbtt_sfnt_dir_in_bounds`, `0001-harden-font-parser-bounds.patch`, and `ra8_stbtt_alloc`.

**Conclusion (`stb_truetype`)**: **Retain; no functional overlap with `libs/fw_gfx`.** Replacing `stb_truetype` requires writing a new first-party Zig `sfnt` parser and TrueType/CFF outline rasterizer with equivalent bounds hardening and fuzz coverage.

## Bounded Changes Executed

- Guard `#include "stb_image.h"` inside `#ifndef RA8_RABOOK_NO_RASTER` in `apps/shared_libs/fw_rabook_compile/src/fw_rabook_pipeline.c`, and remove the unneeded `apps/shared_libs/third_party/stb` include directory from `examples/ek_ra8d2/hw_pending/compile_on_m33/app.zon`.
- Sync `docs/SOUP/retired/stb.md` and `docs/SOUP/README.md` with the current Zig/C consumer paths and 2026-12-12 review record.
- No files in `apps/shared_libs/third_party/stb/` were removed or altered, so `THIRD_PARTY_LICENSES.md`, `tools/ra8_gen/src/sbom_registry.zig`, and `docs/sbom/ra8-firmware.cdx.json` remain unchanged and verified via `ra8_gen sbom --check`.
