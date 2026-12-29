# RA8 E-Reader Codecs, Typography & Storage Stack

> **Platform Scope Overview.**
> Summarizes the freestanding, zero-heap pure-Zig codecs, font/typography
> engines, storage libraries, and OS services provided by `bsikar/ra8-firmware`
> for e-reader products, and documents where higher-level application formats
> live across sibling repositories.
>
> Related specifications:
> - First-party firmware binary formats: [`docs/formats/BINARY_FORMATS.md`](formats/BINARY_FORMATS.md)
> - EPUB element & degradation contract: [`docs/EPUB_CONFORMANCE.md`](EPUB_CONFORMANCE.md)
> - Audio stack conformance: [`docs/AUDIO_CONFORMANCE.md`](AUDIO_CONFORMANCE.md)
> - RA8D2 dual-core CPU0/CPU1 architecture: [`docs/DUAL_CORE.md`](DUAL_CORE.md)
> - RA8D2 memory map: [`docs/MEMORY_MAP.md`](MEMORY_MAP.md)

---

## 1. Platform Libraries in `bsikar/ra8-firmware`

`ra8-firmware` provides the reusable, chip-agnostic codecs, typography,
filesystem, and OS building blocks consumed by e-reader and DAP firmware:

| Domain | Package | Role |
|--------|---------|------|
| **Typography & Fonts** | `libs/codecs/fw_ttf` | Freestanding pure-Zig TrueType/OpenType (`.ttf`/`.otf`) parser, `kern`/`GPOS`/`GSUB`/`vert`, and grayscale rasterizer |
| **Typography & Fonts** | `libs/codecs/fw_layout` | Freestanding line-breaking, hyphenation, justification, and CJK/RTL layout engine |
| **Typography & Fonts** | `libs/os/fw_fonts` | Bundled open-licensed font assets (`Literata`, `RA8UISans`) |
| **Images** | `libs/codecs/fw_imgdec` | Unified zero-heap image decode facade (BMP, PNG, JPEG, WebP dispatch) |
| **Images** | `libs/codecs/fw_jpeg` | Pure-Zig baseline/progressive JPEG decoder |
| **Images** | `libs/codecs/fw_webp` | Pure-Zig WebP (VP8/VP8L) decoder |
| **Archives & Compression** | `libs/codecs/fw_deflate` | Freestanding pure-Zig DEFLATE/zlib/gzip core |
| **Archives & Compression** | `libs/codecs/fw_compress` | Bounded streaming compression/decompression limits |
| **Archives & Compression** | `libs/codecs/fw_xz` | Freestanding pure-Zig XZ/LZMA2 decoder |
| **Archives & Compression** | `libs/codecs/fw_unarch` | Zero-heap ZIP/CBZ/CB7 archive reader |
| **Markup & Storage** | `libs/core/fw_xml` | Bounded pull XML parser and writer (EPUB OPF/NCX/XHTML) |
| **Markup & Storage** | `libs/core/fw_fs` | Freestanding FAT12/16/32 and exFAT filesystem |
| **Display & OS** | `libs/os/fw_gfx`, `libs/os/fw_os`, `libs/os/fw_os_sync` | E-Ink surface/compositor, app lifecycle, OPDS/KOSync/LAN sync primitives |

---

## 2. Out-of-Repo E-Reader Application Formats

Higher-level reader application engines and product-specific container formats
live in their owning repositories rather than `ra8-firmware`:

- **E-Reader & DAP Product Firmware ([`bsikar/ra8-dap-ereader`](https://github.com/bsikar/ra8-dap-ereader)):**
  Owns the reader application UI, EPUB/CBZ/PDF integration, annotations/stats
  persistence, and the SD-streamable `.RDIC` offline EN/JA dictionary format.
- **PDF & DjVu Engines ([`bsikar/fw-pdf`](https://github.com/bsikar/fw-pdf)):**
  Owns pure-Zig freestanding PDF and DjVu parsing and tile rendering.
- **Offline Manga/Document Translation ([`bsikar/fw-translate`](https://github.com/bsikar/fw-translate)):**
  Owns the `TMNT` / `TRN1` / `NPU1` translation pipeline and host model builders.

---

## 3. Standard Formats First

To avoid maintaining custom host converters and bespoke parsers, standard open
formats are decoded directly on-device wherever SRAM and latency budgets allow:

| Content Type | Standard Format | On-Device Engine |
|---|---|---|
| Reflowable books | EPUB 2/3 (`.epub`) | `fw_unarch` + `fw_deflate` + `fw_xml` + `fw_layout` |
| Comics & manga | CBZ / CB7 (`.cbz`, `.cb7`) | `fw_unarch` + `fw_imgdec` (`fw_jpeg`, `fw_webp`, PNG) |
| Fonts | TrueType / OpenType (`.ttf`, `.otf`) | `libs/codecs/fw_ttf` |
| Audio | FLAC, WAV/AIFF, ALAC, DSD, Opus, MP3, AAC/M4B | `libs/drivers/fw_audio` |

---

## 4. Verification Commands

Run codec and typography host tests and freestanding checks:

```bash
# Codec & typography unit tests
(cd libs/codecs/fw_ttf && zig build test)
(cd libs/codecs/fw_layout && zig build test)
(cd libs/codecs/fw_imgdec && zig build test)
(cd libs/codecs/fw_unarch && zig build test)
(cd libs/core/fw_xml && zig build test)
(cd libs/core/fw_fs && zig build test)
```
