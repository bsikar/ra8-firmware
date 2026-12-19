> **Status: RETIRED (RA8FW-1639)** -- Upstream SOUP removed from `build.zig.zon` / `apps/shared_libs/third_party/` and replaced by first-party `fw_imgdec + fw_ttf`.

# SOUP Justification: stb (image / truetype)

Per IEC 61508-3 Section 7.4.2.12 and DO-178C Section 12.1.4, this document
records the qualification basis for accepting the stb single-file
libraries into this firmware as Software Of Unknown Provenance (SOUP).

## Component identity

- **Name**: stb_image and stb_truetype (single-file public-domain
  libraries)
- **Version**:
  - `stb_image.h` v2.30 (per file header).
  - `stb_truetype.h` v1.26 (per file header).
- **Upstream URL**: https://github.com/nothings/stb
- **Local path**: `apps/shared_libs/third_party/stb/`
  - Files in tree (four): `stb_image.h`, `stb_truetype.h`, and the two
    first-party implementation TUs `stb_image_impl.c` and
    `stb_truetype_impl.c` (matching `docs/sbom/upstream/stb.manifest`:
    4 vendored files, 2 of them local).

## Provenance

- **Origin**: Sean Barrett (nothings.org) / RAD Game Tools.
- **License**: Public domain (per file headers); the upstream `stb`
  repo dual-publishes under MIT for jurisdictions that do not recognize
  public domain. No `LICENSE` file is shipped in our subdirectory; the
  in-file headers carry the terms.
- **How it entered our tree**: Vendored individual headers / impl files
  from the upstream stb repository. stb publishes no release tags, so the
  base is pinned to upstream commit
  `31c1ad37456438565541f4919958214b6e762fb4` (2026-04-15), the newest
  upstream revision at vendor-in. `stb_image.h` is byte-identical to
  that base; `stb_truetype.h` deliberately is not, because it carries the
  bounds-hardening enumerated below. It is therefore pinned by a recorded
  upstream base hash PLUS a recorded local content hash, so an edit on top of
  the reviewed patch still fails the gate even though upstream identity cannot
  apply to the file itself.

## Use case in this firmware

- `stb_image`: raster decoding on the reader's image path. The compiled format
  set is JPEG, PNG, **GIF and BMP** (`STBI_ONLY_JPEG` / `_PNG` / `_GIF` /
  `_BMP` in `stb_image_impl.c`); GIF and BMP are silicon-validated by
  `ereader_imgfmt`. GIF in particular is the historically CVE-dense
  loader in this set and is in the hazard scope accordingly. Runtime decoding
  flows through `apps/shared_libs/fw_reflow/src/ra8_img_imgdec.zig` (the
  `fw_imgdec` residual backend bound into `fw_imgdec_mux` by
  `reflow_image.zig`, `apps/shared_libs/fw_rabook_compile/src/fw_rabook_raster.c`,
  and `apps/shared_libs/fw_comic/src/comic_tiles.c`) and directly in
  `apps/shared_libs/fw_rabook_compile/src/fw_rabook_pipeline.c` (when
  `RA8_RABOOK_NO_RASTER` is unset) -- **not** `apps/shared_libs/fw_epub/` or
  `libs/fw_gfx/`, neither of which calls any `stbi_*` function. Host
  tools `tools/rabook_imagepack` and `tools/rabook_viewer` also link it
  through those shared libraries.
- `stb_truetype`: runtime TrueType and CFF/OpenType font parsing and glyph
  rasterization for `apps/shared_libs/fw_reflow/` (`reflow_layout.zig`,
  `reflow_layout_driver.zig`, `reflow_shape.zig`, `reflow_render.zig`,
  `reflow_render_face.zig`) and `apps/shared_libs/fw_epub/src/epub_chapter_abi.zig`,
  consumed by `apps/board/stand_alone/ereader` and `tools/rabook_viewer`.
- Integrity claim category: data-handling (decoders consume locally
  staged image / font payloads).

## Qualification basis

Accepted as-is per IEC 61508-3 Section 7.4.2.12 and DO-178C Section
12.1.4:

- **Service history**: stb single-file libraries are among the most
  widely deployed C libraries in industry, used by major game engines
  and tools since 2009.
- **Open-source community process**: Open GitHub project, large
  community auditing.
- **Bug tracker review**: Issues at https://github.com/nothings/stb/issues
  reviewed. The `stb_truetype.h` header explicitly states "NO SECURITY
  GUARANTEE -- DO NOT USE THIS ON UNTRUSTED FONT FILES". The e-reader
  DOES feed it fully attacker-controlled fonts (EPUB `@font-face`
  resources and book fonts), so it cannot rely on trusted input.
  `stb_image.h` is likewise reached directly by attacker-controlled
  EPUB/CBZ images. Both are hardened against out-of-bounds reads as
  recorded under "Deviations / patches" below.

## Risk mitigation

- Both decoders run only on locally staged content (EPUB payloads);
  there is no network-driven decoding path.
- Decode size is bounded before any pixel is written: `STBI_MAX_DIMENSIONS`
  8192 per axis (`stb_image_impl.c`, T5-03/#179) caps the declared image, and
  every allocation on the path comes from the fixed `ra8_img_arena` bump arena
  (`apps/shared_libs/fw_reflow/`), which returns NULL on exhaustion rather than growing a
  heap this firmware does not have.

## Deviations / patches

The exact set is declared in `tools/ra8_gen/src/sbom_registry.zig` and pinned by
content in `docs/sbom/upstream/stb.manifest`, which the `soup-upstream` gate
re-checks on every CI run: one patched file, one byte-identical file,
two first-party files. The ready-to-build header equals the pinned upstream
bytes plus the single focused
`docs/sbom/patches/stb/0001-harden-font-parser-bounds.patch`; the offline patch
gate proves exact reverse and forward replay. No vendor-wide formatter output is
part of that patch.

`stb_image.h` is byte-identical to the upstream pin. It was not until the upstream-pin sweep:
the vendor-in sweep (`75b635cc7`) ran the project formatter over it, so it
differed from upstream by operator placement, include ordering and macro
continuations throughout. It was restored to upstream's bytes; every security
change attributed to stb_image in this tree (the `STBI_MAX_DIMENSIONS` cap,
T5-03/#179) lives in the first-party `stb_image_impl.c`, not in the header.

`stb_image_impl.c` and `stb_truetype_impl.c` are first-party single translation
units that define `STB_IMAGE_IMPLEMENTATION` / `STB_TRUETYPE_IMPLEMENTATION`
with this project's build knobs. They are not upstream files and never were.

`stb_truetype.h` carries local memory-safety hardening. Upstream
stb_truetype performs no bounds checking on the offsets it reads out of
the font file, so a crafted TrueType/OpenType font drives out-of-bounds
reads once parsing moves past the sfnt table directory. The e-reader
feeds it fully attacker-controlled fonts, so those reads are an
initial-access memory-safety hole (surfaced by the `fuzz_ra8_stbtt`
libFuzzer harness under AddressSanitizer). The vendored file is patched
in place; every change is delimited by an `RA8 LOCAL PATCH` comment that
back-references this document. The patch is minimal and mechanical -- it
adds bounds and allocation-failure checks, it does not restructure the
parser:

- **`stbtt_fontinfo.data_size`**: new field recording the byte length of
  the font buffer. `stbtt_InitFont()` / `stbtt_InitFont_internal()` gain
  a `data_size` parameter so the length is available to every read; all
  first-party call sites pass the true length (three dead upstream
  convenience APIs -- `stbtt_BakeFontBitmap`, `stbtt_PackFontRanges`,
  `stbtt_GetScaledFontVMetrics`, none used by this firmware -- carry no
  length and are left at upstream behaviour via `INT_MAX`).
- **`stbtt__in_bounds()`**: new helper; `[offset, offset+count)` must lie
  inside `[0, data_size)`, computed without wrapping arithmetic.
- **`stbtt_InitFont_internal()`**: bounds the `maxp`, `head`, `hhea` and
  cmap-subtable-directory reads.
- **`stbtt_FindGlyphIndex()`**: bounds the `index_map` subtable header and
  each cmap format arm (0 / 4 / 6 / 12 / 13), including the format-4
  binary-search reads and the attacker-`idRangeOffset`-driven glyph-id
  read.
- **`stbtt__GetGlyfOffset()`**: rejects a negative glyph index, bounds the
  `loca` read, and requires the resolved glyph header to lie inside the
  buffer.
- **`stbtt__GetGlyphShapeTT()`**: bounds the `endPtsOfContours` /
  instruction-length reads and guards every byte of the simple-glyph
  point stream and the composite-component walk against the buffer end;
  gains a recursion-depth cap (`STBTT__MAX_COMPOSITE_DEPTH`) so a
  self-referencing composite cannot overflow the stack.
- **CFF/OTF path**: the CFF `stbtt__buf` is sized to the real remaining
  bytes instead of the upstream bogus 512 MB, so the built-in `stbtt__buf`
  bounds checks fire on a crafted OTF.
- **`stbtt__rasterize_sorted_edges()`**: null-checks the per-scanline
  `STBTT_malloc`. `STBTT_malloc` is wired to the fixed bump arena
  `ra8_stbtt_malloc` (`libs/fw_imgdec/src/ra8_stbtt_alloc.zig`), which returns
  NULL on exhaustion by design (NASA P10 Rule 3, zero dynamic allocation after
  init). Upstream stb never checks this allocation, so a crafted glyph that is
  wide (`result->w > 64`, taking the heap scanline rather than the 129-float
  stack buffer) AND carries a huge edge list -- draining the arena in the
  preceding edge-list allocation -- left `scanline == NULL`, and the following
  `STBTT_memset(scanline,...)` wrote to a NULL pointer (an AddressSanitizer
  SEGV surfaced by `fuzz_ra8_stbtt` inside `stbtt__rasterize_sorted_edges`; the
  same `stbtt_MakeCodepointBitmap` path is reached by the real reader in
  `apps/shared_libs/fw_epub/src/epub_chapter_abi.zig` (`internal_render_into`)). The patch returns early on the NULL,
  rendering that glyph blank -- the same graceful degradation the arena already
  yields elsewhere on exhaustion. The other allocations on this rasterisation
  path already null-check upstream: the edge list (`stbtt__rasterize`), the
  active-edge hheap chunk (`stbtt__hheap_alloc` / `stbtt__new_active`), and the
  `stbtt_FlattenCurves` point / contour-length buffers. The identical guard is
  mirrored in the `STBTT_RASTERIZER_VERSION==1` rasteriser for consistency,
  though the firmware builds version 2.

On any out-of-bounds condition the font (or the individual glyph) is
rejected cleanly -- an empty glyph or an init/lookup failure -- never a
read past the buffer; on arena exhaustion the glyph is likewise rendered
blank rather than dereferencing a NULL allocation. Regression reproducers are
committed under `tests/fuzz/corpus/fuzz_ra8_stbtt/crash-*`: the out-of-bounds
`loca` case is additionally hand-minimised into `tests/graphics/src/test_ra8_stbtt_guard.c`,
and the arena-exhaustion NULL-deref case is replayed on every `fuzz_ra8_stbtt`
sweep (`scripts/checks/run_fuzz.sh`), so a regression re-aborts under
AddressSanitizer.

## Last review date

- Reviewed: 2026-05-02
- File list, use case and decode bounds re-verified against the tree and
  corrected: 2026-08-04. `stb_image_impl.c` was missing from the file
  list, the call sites named two libraries that call nothing, and the compiled
  GIF/BMP loaders were unstated.
- stb_truetype.h memory-safety hardening: 2026-07-15
- stb_truetype.h rasteriser arena-exhaustion NULL-deref guard: 2026-07-25
- SOUP reduction evaluation against `libs/fw_imgdec` and `libs/fw_gfx`:
  2026-12-12 (retain both components; see [stb-evaluation.md](stb-evaluation.md))
- Expected re-review by: 2027-05-02
