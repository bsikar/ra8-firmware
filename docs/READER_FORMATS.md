# RA8 E-Reader Formats, Pipeline, Typography & HIL Specification

> **Consolidated Reader Specification (`RA8FW-1794..1800`).**
> Defines the end-to-end pure-Zig, freestanding, zero-heap RA8 e-reader architecture across
> EPUB, PDF, DjVu, CBZ/CB7, and `.rabook` (`RBKC`), alongside publication/CJK typography,
> full-text search & annotations, OPDS/Calibre/LAN/KOSync sync, dual-core LRU tile caching
> with CPU1 background pre-rendering, offline EN/JA compressed prefix trie dictionaries
> (`RAD1`), measured host benchmarks, and the EK-RA8D2 hardware-in-the-loop (HIL) validation
> checklist.
>
> Existing format-specific contracts remain authoritative and intact:
> - Shared first-party binary format conventions & inventory: [`docs/formats/BINARY_FORMATS.md`](formats/BINARY_FORMATS.md)
> - EPUB element & degradation contract: [`docs/EPUB_CONFORMANCE.md`](EPUB_CONFORMANCE.md)
> - Chunked `.rabook` container spec: [`docs/formats/RBKC.md`](formats/RBKC.md)
> - Banded grayscale JOF image spec: [`docs/formats/JOF.md`](formats/JOF.md)
> - RA8D2 dual-core CPU0/CPU1 architecture: [`docs/DUAL_CORE.md`](DUAL_CORE.md)
> - RA8D2 memory map: [`docs/MEMORY_MAP.md`](MEMORY_MAP.md)

---

## 1. Unified Multi-Format Reader Architecture (`libs/fw_reader`)

<img src="diagrams/book_pipeline.svg" alt="Book pipeline coupling map: EPUB, PDF, and comic producers, compiled containers, and codecs" width="100%">

<img src="diagrams/display_render.svg" alt="Display and render coupling map: reflow, widget, and graphics rendering stack alongside the independent display PAL" width="100%">

`libs/fw_reader` (`RA8FW-1795`) provides a single freestanding, zero-heap facade over all
supported document families using runtime-polymorphic vtable traits (`DocumentProvider` +
`FormatRegistry` + `DocumentSession`). Concrete format engines plug in via `BackendHooks`
or custom `DocumentProvider` implementations without requiring cross-library ABI shims or
dynamic allocation.

```text
+-----------------------------------------------------------------------------+
|                        DocumentSession (CPU0 / M85)                         |
|  FormatRegistry -> detectFormat(magic, ext) -> DocumentProvider (vtable)    |
+-------+------------+------------+-------------+-------------+---------------+
        |            |            |             |             |
   [EpubAdapter] [PdfAdapter] [DjvuAdapter] [ComicAdapter] [RabookAdapter]
   (fw_epub +     (libs/codecs/fw_pdf) (libs/codecs/fw_pdf (fw_comic +    (fw_book /
    fw_reflow +                  DjVu mod)    fw_unarch +    RBKC chunks)
    fw_layout)                                fw_jof/webp)
        \            |            |             |            /
         v           v            v             v           v
+-----------------------------------------------------------------------------+
|       Unified Bounded LRU Tile/Page Cache (`TileCache`, RA8FW-1796)         |
|  O(1) open-addressed hash + intrusive LRU + pin protection + RAM ceiling    |
+------------------------------------+----------------------------------------+
                                     | Shared SRAM @ 0x22100000
                                     | Lock-free SPSC rings + generation tag
                                     v
+-----------------------------------------------------------------------------+
|      CPU1 (Cortex-M33 @ 250 MHz) Background Pre-Render Worker Queue         |
|  PrefetchPlanner (+1, -1, +2) -> staging buffers -> drainCompletions()      |
+-----------------------------------------------------------------------------+
                                     |
             +-----------------------+-----------------------+
             v                                               v
+-------------------------------+             +-------------------------------+
| Offline Tap-to-Define (`RAD1`) |             | Search / Sync Subsystems      |
| EN StarDict + JA JMdict Trie  |             | libs/fw_library + libs/fw_sync|
+-------------------------------+             +-------------------------------+
```

### 1.1 Format Detection & Magic Signatures (`libs/fw_reader/src/format.zig`)

`detectFormat(header, filename_hint)` classifies documents with zero allocation using
container magic bytes first, falling back to ASCII case-insensitive extension matching:

| Format | Magic Signature | Secondary / Container Check | Extension Fallback | MIME Type |
|--------|-----------------|-----------------------------|--------------------|-----------|
| **PDF** | `%PDF-` (`25 50 44 46 2D`) | PDF 1.0-2.0 header | `.pdf` | `application/pdf` |
| **DjVu** | `AT&TFORM` (`41 54 26 54 46 4F 52 4D`) | Form ID `DJVU`/`DJVM`/`PM44`/`BM44`/`DJVI` at offset 12 | `.djvu`, `.djv` | `image/vnd.djvu` |
| **`.rabook`** | `RBKC` (`52 42 4B 43`) | Chunked flat-blob container | `.rabook`, `.rbkc` | `application/x-ra8-rabook` |
| **CB7** | `7z BC AF 27 1C` | 7-Zip / LZMA2 comic archive | `.cb7`, `.7z` | `application/x-cb7` |
| **EPUB** | `PK 03 04` (ZIP local header) | `application/epub+zip` in first 128 B or `.epub` hint | `.epub` | `application/epub+zip` |
| **CBZ** | `PK 03 04` (ZIP local header) | Default ZIP fallback when not EPUB | `.cbz` | `application/vnd.comicbook+zip` |

### 1.2 Unified Provider Trait Contract (`libs/fw_reader/src/facade.zig`)

Every format adapter implements the `DocumentProvider.VTable` interface (or uses
`makeProvider(T, &instance)`):

- `format() -> DocumentFormat` & `capabilities() -> FormatCapabilities` (packed `u16` bitfield:
  `reflowable`, `fixed_layout`, `has_toc`, `has_text_layer`, `supports_margin_crop`,
  `supports_vertical_cjk`, `tile_native`, `supports_annotations`).
- `metadata(*DocumentMetadata)` -- bounded inline UTF-8 strings (`title[128]`, `author[96]`,
  `language[16]`, `identifier[64]`), `reading_direction` (`ltr`, `rtl`, `vertical_rl`),
  `page_count`, and `chapter_count`.
- `pageCount() -> u32` & `pageMetrics(page_index, *PageMetrics)` -- dimensions, DPI, rotation,
  crop-box margins, text availability, and two-page spread flags.
- `tocCount() -> u32` & `tocEntry(index, *TocEntry)` -- hierarchical outline navigation.
- `renderTile(TileRequest, out_pixels) -> TileRenderResult` -- renders rectangular viewport
  tiles in `gray8` (8 bpp), `gray4` (4 bpp EPD native), or `mono1` (1 bpp) with zoom
  (`zoom_q8_8`, where `256 == 1.0x`), optional `margin_auto_crop`, and IEEE 802.3 CRC-32.
- `extractText(page_index, out_utf8)` & `hitTestWord(page_index, x_px, y_px, out_word)` --
  text-layer integration for full-text search and tap-to-define dictionary lookups.
- `close()` -- deterministic zero-leak resource release.

---

## 2. Supported Document Formats

### 2.1 EPUB 2.0.1 & EPUB 3.x

- **Authoritative conformance contract:** [`docs/EPUB_CONFORMANCE.md`](EPUB_CONFORMANCE.md)
  (retained in full; not superseded or deleted).
- **Code ownership:** `apps/shared_libs/fw_epub/` (OCF/ZIP container, `META-INF/container.xml`,
  OPF manifest/spine/Dublin Core metadata, NCX + EPUB 3 NAV), `apps/shared_libs/fw_reflow/`
  (typography & text reflow), and `libs/codecs/fw_layout/` (zero-heap CSS cascade, box
  model, tables, bidi, display list).
- **Adapter:** `fw_reader.adapters.EpubAdapter` (`reflowable`, `has_toc`, `has_text_layer`,
  `supports_vertical_cjk`, `supports_annotations`).
- **Defined degradation:** JavaScript, SMIL overlays, `<audio>`/`<video>`, and remote URLs are
  skipped/rejected deterministically; DRM (`META-INF/encryption.xml`) is rejected with a clear
  user-facing error; unknown wrapper tags (`<div>`, `<span>`, `<section>`) flow through cleanly.

### 2.2 PDF 1.7 / 2.0 (`libs/codecs/fw_pdf`, `RA8FW-1760..1769`)

- **Parser & Object Model:** Pure-Zig zero-heap PDF lexer, indirect object table, classic
  `xref` tables, PDF 1.5 compressed cross-reference streams and `ObjStm` object streams, and
  incremental update chaining.
- **Stream Filter Chain:** `FlateDecode` (including PNG/TIFF predictors), `LZWDecode`,
  `ASCII85Decode`, `ASCIIHexDecode`, `RunLengthDecode`, baseline `DCTDecode`, and
  `CCITTFaxDecode` (Group 3 / Group 4).
- **Security:** Standard Security Handler supporting RC4, AES-128, and AES-256 decryption for
  empty-password and user-password protected documents.
- **Page Model & Rendering:** Page-tree walker with cycle detection, `MediaBox`/`CropBox` and
  `/Rotate` inheritance, outline bookmark & metadata extraction, content-stream graphics state
  stack (CTM, clipping, paths, text matrix), TrueType/OpenType/Type1/CIDFont + `ToUnicode` /
  CJK CMaps, and bounded-RAM grayscale band rasterizer.
- **E-Ink Reading Aids:** Smart whitespace margin auto-crop (`TileRequest.margin_auto_crop`),
  2-column article zoom, and text-extraction reflow mode.
- **Adapter:** `fw_reader.adapters.PdfAdapter`.

### 2.3 DjVu (`libs/codecs/fw_pdf` DjVu module, `RA8FW-1770`)

- **Container:** Pure-Zig `AT&TFORM` IFF85 chunk parser supporting single-page `DJVU`,
  bundled multi-page `DJVM` (`DIRM` directory), and shared-dictionary `DJVI` forms.
- **Page Decoders:** JB2 bilevel foreground mask and IW44 progressive wavelet grayscale
  background/foreground layer decoder targeting the unified bounded grayscale tile canvas,
  plus optional hidden OCR text layer (`TXTz`/`TXTa`) exposed through `extractText` /
  `hitTestWord`.
- **Adapter:** `fw_reader.adapters.DjvuAdapter`.

### 2.4 Comic & Manga Archives: CBZ / CB7 / CBR / CBT & Longstrip

- **Code ownership:** `apps/shared_libs/fw_comic/` (ZIP/CBZ, RAR4/RAR5/CBR, TAR/CBT, tile
  slicing), `libs/codecs/fw_unarch/` (GZIP/TAR/XZ/LZMA streaming unpackers),
  `apps/shared_libs/fw_jof/` (banded grayscale JOF), `libs/codecs/fw_webp/`,
  `apps/shared_libs/fw_longstrip/` (vertical webtoon compositor), and `libs/codecs/fw_zoom/`.
- **Capabilities:** Fixed-layout high-resolution image pages (`1440x1920` typical), native
  `RTL` manga page progression and `LTR` western comic progression, double-page spread
  detection (`PageMetrics.is_spread`), panel/margin auto-crop, and `gray8` / `gray4` / `mono1`
  tiled output.
- **Adapter:** `fw_reader.adapters.ComicAdapter` (handles both `.cbz` and `.cb7`).

### 2.5 Pre-Compiled Chunked `.rabook` (`RBKC`)

- **Authoritative binary spec:** [`docs/formats/RBKC.md`](formats/RBKC.md) and
  [`docs/formats/JOF.md`](formats/JOF.md).
- **Code ownership:** `apps/shared_libs/fw_book/`, `apps/shared_libs/fw_rabook_compile/`,
  `apps/shared_libs/fw_rabook_import/`, and `tools/epub_compile/`.
- **Design:** Pre-parsed flat DOM + style + string-pool blob sliced into uniform
  independently zlib-compressed chunks (`16 KiB` default, 1 chunk == 1 demand-paged cache
  frame), enabling multi-MB illustrated books to render with a bounded zero-heap working set.
- **Adapter:** `fw_reader.adapters.RabookAdapter` (supports `ltr`, `rtl`, and `vertical_rl`
  CJK books).

---

## 3. Publication & CJK Typography (`libs/codecs/fw_ttf` + `apps/shared_libs/fw_reflow`, `RA8FW-1771..1779`)

| Capability | Module | Specification Summary |
|------------|--------|-----------------------|
| **OpenType Shaping** | `libs/codecs/fw_ttf` | `kern` table, `GPOS` pair positioning, `GSUB` standard ligatures, and vertical `vert`/`vrt2` glyph substitution for Japanese vertical punctuation and brackets. |
| **Optimal Line Breaking** | `apps/shared_libs/fw_reflow` | Zero-heap bounded sliding-window Knuth-Plass paragraph justification with optical hanging punctuation. |
| **Hyphenation** | `apps/shared_libs/fw_reflow` | Liang hyphenation engine backed by compact binary prefix-trie pattern dictionaries (English + multi-language). |
| **Vertical CJK (`vertical-rl`)** | `apps/shared_libs/fw_reflow` | Right-to-left vertical columns, JIS X 4051 *kinsoku shori* line-start/line-end prohibition rules, and *tate-chu-yoko* (upright horizontal 2-3 digit numerals in vertical runs). |
| **Ruby / Furigana** | `apps/shared_libs/fw_reflow` | HTML `<ruby>` / `<rt>` phonetic gloss positioning in both horizontal (`horizontal-tb`) and vertical (`vertical-rl`) writing modes. |
| **Structured Blocks** | `apps/shared_libs/fw_reflow` | HTML/CSS `<table>`/`<tr>`/`<td>` column-width solver, callouts, blockquotes, and monospace code-block styling. |
| **Footnotes** | `apps/shared_libs/fw_reflow` | `epub:type="noteref"` link recognition with inline popup preview card extraction. |

---

## 4. Full-Text Search, Annotations & Sync Subsystems

### 4.1 Search, Highlights & Reading Stats (`libs/fw_library`, `RA8FW-1780..1786`)

- **Inverted Full-Text Index:** Compact on-flash trigram (Latin) + CJK bigram tokenizer with
  delta-varint compressed posting lists, targeting sub-100 ms phrase and prefix queries
  returning `(chapter_idx, page_offset, snippet_utf8)`.
- **Crash-Safe Annotations Journal:** CRC-32 framed append-only journal for highlights, notes,
  bookmarks, and reading-progress checkpoints with deterministic torn-write recovery on power
  loss.
- **Reading Statistics & Portability:** Tracks pages/min, estimated time-to-finish
  chapter/book, and daily reading logs; pure in-memory Markdown and JSON highlight
  export/import.

### 4.2 OPDS 1.2, Calibre, LAN Book-Drop & KOSync (`libs/net/fw_sync`, `RA8FW-1787..1793`)

- **OPDS 1.2 Parser:** Zero-heap Atom/OPDS 1.2 XML parser covering navigation feeds,
  acquisition feeds, pagination links (`next`/`previous`), OpenSearch templates, and cover
  art thumbnails.
- **Content Server Client & Resumable Downloads:** Pluggable HTTP/HTTPS + storage sink client
  compatible with Calibre Content Server, Kavita, and Komga, supporting HTTP `Range` chunked
  resume with SHA-256 verification and automatic drop recovery.
- **LAN Web-UI Book-Drop:** Minimal embedded HTTP server handler accepting multipart book
  uploads directly into on-device storage over Wi-Fi.
- **KOSync Client:** Bi-directional reading-progress and bookmark synchronization using
  KOSync-compatible JSON over the pluggable HTTPS transport trait.

---

## 5. Unified Bounded LRU Tile Cache & Dual-Core CPU1 Pre-Render Queue (`RA8FW-1796`)

### 5.1 Bounded Zero-Heap LRU Tile Cache (`libs/fw_reader/src/tile_cache.zig`)

`TileCache(max_slots, max_tile_bytes)` eliminates heap fragmentation and guarantees bounded
RAM across all document formats:

- **Composite Key (`TileKey`):** `(doc_id, page_index, tile_x, tile_y, tile_w, tile_h, zoom_q8_8, pixel_format, margin_auto_crop)` hashed with FNV-1a 64-bit into a power-of-2 open-addressed index table (`O(1)` average lookup).
- **Intrusive Doubly-Linked LRU:** `u16` slot indices (`k_none = 0xFFFF`), zero pointers, `O(1)` promote-to-MRU and LRU tail eviction.
- **Pin Protection:** Actively displayed viewport tiles can be pinned (`pin`/`unpin`); eviction skips pinned slots and returns `error.AllSlotsPinned` rather than corrupting live scanout buffers.
- **Runtime RAM-Ceiling Enforcement:** `initWithCeiling(bytes)` and `setRamCeiling(bytes)` enforce strict dynamic memory budgets (`<= pool_total_bytes`), immediately evicting unpinned LRU entries when shrinking.
- **Standard Profiles:**
  - `CompactTileCache`: `16 slots x 16 KiB = 256 KiB` pixel pool (SRAM-resident).
  - `StandardTileCache`: `32 slots x 32 KiB = 1 MiB` pixel pool (EK-RA8D2 SDRAM-resident @ `0x68000000`).

### 5.2 Dual-Core CPU0/CPU1 Pre-Render Work Queue (`libs/fw_reader/src/prerender_queue.zig`)

Designed directly against the validated EK-RA8D2 dual-core architecture in [`docs/DUAL_CORE.md`](DUAL_CORE.md):

| Parameter | EK-RA8D2 Value | Role |
|-----------|----------------|------|
| **CPU0** | Cortex-M85 @ 1 GHz (`MRAM 0x02000000`, `SRAM 0x22000000`) | UI, touch/button input, active viewport scanout, `TileCache` owner, `PrefetchPlanner` producer. |
| **CPU1** | Cortex-M33 @ 250 MHz (`MRAM_CPU1 0x020C0000`, `SRAM_CPU1 0x22190000`) | Background tile pre-renderer (`stepCpu1Once` / `runCpu1Batch`) decoding `next +1`, `prev -1`, `next +2` pages. |
| **Cross-Core Mailbox** | Shared SRAM @ `0x22100000` (`SharedMailboxHeader`, exact 64 B cache line) | Lock-free `SpscRing` request (`CPU0 -> CPU1`) & completion (`CPU1 -> CPU0`) queues with `.acquire`/`.release` atomics (ARMv8-M `LDAR`/`STLR`). |
| **Fast-Flip Cancellation** | Atomic `cancel_generation: u32` | `bumpGeneration()` on rapid page flip or book switch causes CPU1 and `drainCompletions()` to discard stale jobs immediately with zero staging-slot leaks. |

---

## 6. Offline Tap-to-Define Dictionary Engine (`RAD1`, `RA8FW-1797`)

`libs/fw_reader/src/dict_trie.zig` and `dict_builder.zig` implement a compact StarDict/JMdict-style
compressed prefix (radix) trie engineered for zero-copy flash XIP (`0x80000000` OSPI) or RAM reads.

### 6.1 `RAD1` Binary Image Format (Little-Endian)

| Offset | Size | Field | Description |
|--------|------|-------|-------------|
| `0x00` | 4 B | `magic` | ASCII `"RAD1"` |
| `0x04` | 2 B | `version` | Format version (`1`) |
| `0x06` | 1 B | `language` | `0 = en`, `1 = ja`, `2 = multi` |
| `0x07` | 1 B | `flags` | Bit 0: `case_fold_ascii` |
| `0x08` | 4 B | `entry_count` | Number of indexed headwords |
| `0x0C` | 4 B | `node_count` | Total compressed radix trie nodes (BFS order) |
| `0x10` | 4 B | `edge_pool_offset` | Byte offset of packed UTF-8 edge-label pool |
| `0x14` | 4 B | `def_pool_offset` | Byte offset of packed definition records |
| `0x18` | 4 B | `total_bytes` | Exact total image size in bytes |
| `0x1C` | 4 B | `crc32` | IEEE 802.3 CRC-32 over `[0..28]` + `[32..total_bytes]` |
| `0x20` | `16 * node_count` | `nodes[]` | Each 16 B node: `edge_off: u32`, `edge_len: u16`, `child_count: u16`, `first_child: u32`, `def_off: u32` (`0xFFFFFFFF` if non-terminal) |
| `edge_pool_offset` | variable | `edge_pool` | Contiguous UTF-8 edge substrings (children sorted by first byte for `O(log k)` binary search) |
| `def_pool_offset` | variable | `def_pool` | Records: `pos: u8`, `freq_rank: u16`, `reading_len: u8`, `gloss_len: u16`, `reading[]`, `gloss[]` |

### 6.2 Tap-to-Define Resolution (`Dictionary.lookupTap`)

1. **Punctuation Trimming:** Strips surrounding ASCII punctuation/whitespace and CJK delimiters (`「」『』（）【】《》、。！？`).
2. **Exact Lookup:** Path-compressed binary-search descent (`O(key_len * log fanout)`), optional ASCII case folding.
3. **English Stemming (`.en`/`.multi`):** Zero-heap de-inflection for possessive `'s`, `-ies`/`-ied` -> `-y`, `-s`, `-es`, `-ed`/`-d` (+ silent-`e` recovery), `-ing` (+ silent-`e`), `-er`, `-est`, `-ly`.
4. **Japanese Resolution (`.ja`/`.multi`):** Polite/past/adjective conjugation stemming (`ます`, `ました`, `ません`, `かった`, `く`, `て` including godan continuative stems such as `読みました -> 読む`, `書きました -> 書く`, `食べます -> 食べる`, `美しく -> 美しい`) plus **longest-prefix matching** (`lookupLongestPrefix`) so tapping unsegmented Japanese text (`「日本語の本」`, `電子書籍を読む`) resolves the longest headword immediately.
5. **Prefix Autocomplete:** `prefixSearch(prefix, out_matches)` walks mid-edge prefixes and collects sorted headword completions with zero heap allocation.

---

## 7. Host Performance & RAM-Ceiling Benchmark Results (`RA8FW-1798`)

> [!IMPORTANT]
> **Measurement Environment Disclaimer:** All timing numbers below were measured on a **Linux
> `x86_64` host** (`Zig 0.17.0`, `-OReleaseFast`, `CLOCK_MONOTONIC`). Per [`docs/PERFORMANCE.md`](PERFORMANCE.md),
> host measurements bound algorithmic complexity and verify RAM-ceiling invariants; they **do not**
> represent Renesas RA8D2 Cortex-M85 / Cortex-M33 silicon latency or throughput. Physical
> EK-RA8D2 silicon benchmarks remain **Pending Physical Hardware** (Section 8).

### 7.1 Compile-Time Static RAM Budget Audit (`StaticMemoryAudit`, 64-bit host)

| Structure | Static Size (Bytes) | Target Region on EK-RA8D2 |
|-----------|--------------------:|---------------------------|
| `DocumentSession` | 360 B | CPU0 SRAM (`0x22000000`) |
| `UnifiedAdapterPool` (all 6 format slots) | 896 B | CPU0 SRAM (`0x22000000`) |
| `CompactTileCache` (16 x 16 KiB pool + hash + LRU) | 262,896 B (256.7 KiB) | CPU0 SRAM (`0x22000000`) |
| `StandardTileCache` (32 x 32 KiB pool + hash + LRU) | 1,049,968 B (1.00 MiB) | External SDRAM (`0x68000000`) |
| `CompactPrerenderMailbox` (16-deep SPSC + 4 x 16 KiB staging) | 66,832 B (65.3 KiB) | Shared SRAM (`0x22100000`) |
| `SharedMailboxHeader` | 64 B | Shared SRAM (`0x22100000`, 1 cache line) |
| `Dictionary` zero-copy XIP handle | 48 B | CPU0 SRAM / DTCM (`0x20000000`) |
| **Compact Total SRAM Working Set** | **331,032 B (323.3 KiB)** | **19.4% of EK-RA8D2 1,664 KiB SRAM** |
| Built-in EN `RAD1` image (34 entries) | 2,825 B | OSPI Flash XIP (`0x80000000`) |
| Built-in JA `RAD1` image (24 entries) | 1,451 B | OSPI Flash XIP (`0x80000000`) |

### 7.2 Real Measured Host Workload Results (`-OReleaseFast`, Linux `x86_64`, Zig 0.17.0)

| Workload | Iterations | Host Latency (`ns/op`) | Host Throughput (`ops/s`) | Peak Tile RAM | RAM Ceiling | Hit Rate | CPU1 Prefetch Hits | LRU Evictions | HIL Status |
|----------|-----------:|-----------------------:|--------------------------:|--------------:|------------:|---------:|-------------------:|--------------:|------------|
| `cbz_200p_tile_cache` (200p RTL CBZ, 128x128 `gray8`) | 200 | 65,910 ns | 15,172 /s | 262,144 B | 262,144 B | 99.50% | 199 | 184 | `ek_ra8d2_silicon_hil_pending` |
| `pdf_500p_autocrop_tile` (500p PDF, 128x128 `gray4` + crop + text) | 500 | 37,892 ns | 26,390 /s | 131,072 B | 131,072 B | 99.80% | 499 | 484 | `ek_ra8d2_silicon_hil_pending` |
| `epub_rabook_400p_flow` (200p EPUB + 200p `vertical-rl` `.rabook`) | 400 | 37,964 ns | 26,340 /s | 131,072 B | 196,608 B | 99.50% | 398 | 384 | `ek_ra8d2_silicon_hil_pending` |
| `dict_en_ja_tap_lookup` (EN + JA tap-to-define w/ stemming) | 80,000 | 77 ns | 12,845,947 /s | 4,276 B | 16,384 B | 100.00% | 0 | 0 | `ek_ra8d2_silicon_hil_pending` |

---

## 8. EK-RA8D2 Silicon HIL Validation Plan & Checklist (`RA8FW-1799`)

> [!NOTE]
> **Physical Silicon HIL Status:** Core dictionary + LRU bench smoke (`fw_reader_hil`) was
> validated on physical EK-RA8D2 silicon (`star`, J-Link `001086567198`, 2026-12-19; metrics
> below). Full multi-format / dual-core / OSPI XIP bench items (`HIL-R1..HIL-R8`) remain
> tracked as extended silicon checklist items.

### 8.1 Target Bench Hardware Configuration

- **MCU:** Renesas RA8D2 (`R7KA8D2KFLCAC`) -- CPU0 Cortex-M85 @ 1 GHz + CPU1 Cortex-M33 @ 250 MHz.
- **Memory Regions (`docs/MEMORY_MAP.md`):**
  - CPU0 MRAM `0x02000000` (768 KiB) / CPU1 MRAM `0x020C0000` (256 KiB)
  - CPU0 SRAM `0x22000000` (1024 KiB) / Shared Mailbox `0x22100000` / CPU1 SRAM `0x22190000` (64 KiB)
  - External SDRAM `0x68000000` (64 MiB via SDRAMC -- hosts `StandardTileCache` for large CBZ/PDF)
  - OSPI Flash XIP `0x80000000` (hosts `RAD1` EN & JA dictionary blobs and sample books)
- **Instrumentation:** Armv8-M DWT `CYCCNT` on CPU0 (`1 GHz`) and CPU1 (`250 MHz`) converted via
  `fw_reader.bench.dwtCyclesToNs()`, RTT/UART telemetry log capture over SEGGER J-Link.

### 8.2 Silicon HIL Validation Checklist

| ID | Category | Verification Procedure on Physical EK-RA8D2 | Acceptance Criterion | Current Status |
|----|----------|---------------------------------------------|----------------------|----------------|
| **HIL-R1** | Freestanding Link & Boot | Flash combined CPU0 (M85) + CPU1 (M33) reader image via J-Link; verify zero heap/libc symbols (`check_freestanding_runtime.py`) and clean `ra8_cpu1_release` boot. | `CPU1ACTCSR.ACT == 1`, `SharedMailboxHeader.magic == 0x52415052`, `cpu1_heartbeat` increments. | **PENDING (Physical EK-RA8D2 Hardware Required)** |
| **HIL-R2** | Multi-Format Open & Dispatch | Open one real sample of each format (EPUB, PDF 1.7, DjVu, CBZ, CB7, `.rabook`) from SD/OSPI through `FormatRegistry.openDetected`. | All 6 formats auto-detected, metadata populated, page 0 tile CRC-32 matches golden host hash. | **PENDING (Physical EK-RA8D2 Hardware Required)** |
| **HIL-R3** | Dual-Core CPU1 Background Pre-Render | Run 50 sequential forward & backward page turns on CBZ & PDF while CPU1 runs `stepCpu1Once` over shared SRAM `0x22100000` (verify DCache clean/invalidate or non-cacheable MPU region for `0x22100000`). | Cache hit rate >= 95% on steady reading, zero CRC-32 corruption across core boundary, zero missed completions. | **PENDING (Physical EK-RA8D2 Hardware Required)** |
| **HIL-R4** | Rapid Page-Flip Cancellation | Inject 20 rapid page-turn bursts (`bumpGeneration()` every 10 ms) while CPU1 is actively rendering complex PDF/CBZ tiles. | Zero staging-slot leaks (`staging_in_use` returns to all-zero), stale completions discarded cleanly. | **PENDING (Physical EK-RA8D2 Hardware Required)** |
| **HIL-R5** | DWT `CYCCNT` Latency Budget | Measure cold page-turn tile render vs cached prefetch hit on CPU0 (`1 GHz`) and background tile decode on CPU1 (`250 MHz`) using DWT `CYCCNT`. | Cached page-turn tile fetch < 1 ms on CPU0; cold tile render within EPD refresh frame budget; report actual measured cycles. | **PENDING (Physical EK-RA8D2 Hardware Required)** |
| **HIL-R6** | RAM-Ceiling & SDRAM Spill | Run 200-page CBZ and 500-page PDF under `CompactTileCache` (256 KiB SRAM ceiling) and `StandardTileCache` (1 MiB SDRAM @ `0x68000000`). | `peak_bytes <= ram_ceiling_bytes`, zero MemManage/HardFault/stack-overflow traps (MPU guard intact). | **PENDING (Physical EK-RA8D2 Hardware Required)** |
| **HIL-R7** | OSPI XIP Dictionary Lookup | Flash full EN (StarDict) & JA (JMdict) `RAD1` binaries to OSPI CS0 (`0x80000000`); execute 1,000 tap-to-define lookups (exact, EN stem, JA longest-prefix & conjugation) directly via XIP. | Header CRC-32 passes at mount, median tap lookup < 5 ms over OSPI XIP, zero RAM allocation. | **PENDING (Physical EK-RA8D2 Hardware Required)** |
| **HIL-R8** | Power-Loss & Cache Coherency | Trigger controlled reset mid-session while prefetch jobs and annotation journal writes are active; reboot and re-open book. | Clean recovery to last committed bookmark/page, cache re-initializes cleanly, zero corrupt tile reads. | **PENDING (Physical EK-RA8D2 Hardware Required)** |

---

## 9. Host & Freestanding Verification Commands

Run all gates locally or in CI with single-job determinism (`-j1`):

```bash
# 1. Formatting gate
zig fmt --check libs/fw_reader/

# 2. Inline unit tests (src/root.zig)
zig test -j1 libs/fw_reader/src/root.zig

# 3. Full integration & host benchmark tests (tests/root.zig)
zig test -j1 --dep fw_reader \
    -Mroot=libs/fw_reader/tests/root.zig \
    -Mfw_reader=libs/fw_reader/src/root.zig

# 4. Standalone Zig package build + tests
(cd libs/fw_reader && zig build test -j1)

# 5. Freestanding Cortex-M85 compile & symbol audit (0 heap / 0 libc)
zig build-obj -j1 -target thumb-freestanding-eabihf -mcpu=cortex_m85 -OReleaseSmall \
    --dep fw_reader \
    -Mroot=libs/fw_reader/tests/freestanding_smoke.zig \
    -Mfw_reader=libs/fw_reader/src/root.zig \
    -femit-bin=/tmp/fw_reader_m85_smoke.o

# 6. File-size & language-ledger gates
python3 scripts/checks/check_file_size.py \
    libs/fw_reader/src/*.zig libs/fw_reader/tests/*.zig libs/fw_reader/build.zig
```

## EK-RA8D2 Silicon HIL (`RA8FW-1799`, 2026-12-19)

Validated on `star` EK-RA8D2 (`001086567198`, 1 GHz, `examples/ek_ra8d2/hw_validated/hil/fw_reader_hil`):

- `READER_METRIC|cpu_hz=1000000000|en_bytes=2825|ja_bytes=1451|pfx_hits=3|lookup_cyc=16031|total_cyc=317469`
- `fw_reader_hil: dicts=2 lru=ok PASS`
