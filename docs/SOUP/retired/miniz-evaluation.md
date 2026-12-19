> **Status: RETIRED (RA8FW-1639)** -- Upstream SOUP removed from `build.zig.zon` / `apps/shared_libs/third_party/` and replaced by first-party `fw_deflate`.

# SOUP Evaluation: `miniz` vs Zig 0.17.0 `std.compress.flate` and `std.zip`

- **Date**: 2026-12-12
- **Ticket**: `RA8FW-1586` (parent `RA8FW-1434`)
- **Status**: **Retain `miniz` on Zig 0.17.0** (full SOUP removal blocked by `std.zip` freestanding gaps and `flate.Decompress` 64 KiB ring requirement; partial `compress`/`unarch_gzip` churn deferred to avoid duplicating DEFLATE while `miniz` remains required)
- **Component**: `apps/shared_libs/third_party/miniz/` (`miniz.c` + `miniz.h`, internal `MZ_VERSION` `11.0.2`, pinned artifact `miniz-3.0.2.zip` + `0001-use-ra8-assertion-policy.patch`)
- **Qualification record**: [miniz.md](miniz.md)

## Context

As part of the SOUP reduction pass (`RA8FW-1434`), `apps/shared_libs/third_party/miniz/` was evaluated against Zig `0.17.0`'s standard library (`std.compress.flate` and `std.zip`) to determine whether `miniz` can be retired from the tree and SBOM.

## Complete Consumer and Build Inventory

1. **ZIP archive consumers (`mz_zip_reader_*` / `mz_zip_writer_*`):**
   - `apps/shared_libs/fw_epub/` (`epub_open_abi.zig`, `epub_entry_abi.zig`, `epub_chapter_abi.zig`, `epub_fs_abi.zig`, `epub_miniz_alloc.h` 160 KiB heap-free arena `epub_miniz_workspace_t`): uses `mz_zip_reader_init_mem`, `mz_zip_reader_init_cfile` / `m_pRead`, `mz_zip_reader_locate_file`, `mz_zip_reader_file_stat`, `mz_zip_reader_extract_to_mem`, and streaming entry cursor `mz_zip_reader_extract_iter_new` / `next` / `free`.
   - `apps/shared_libs/fw_comic/src/comic_cbz.c`: CBZ archive parsing via `mz_zip_reader_*` over `epub_miniz_arena`.
   - `apps/shared_libs/mdl/`: host download/archive utilities (`mz_zip_writer` + `tdefl`).
   - `apps/board/stand_alone/ereader/app.zon` (`ra8d2-ereader_ns`, `STACK_BYTES = 2200`): compiles `miniz.c` into the NS reader image.
2. **Streaming PNG IDAT ring-buffer consumer (`tinfl`):**
   - `apps/shared_libs/fw_jof/src/jof_abi.zig` (`k_jof_png_ring = 32 KiB`, `tinfl_decompressor` = `8,376` B on 64-bit / `8,364` B on 32-bit ARM): streams PNG scanlines through a 32 KiB wrapping ring buffer.
3. **Stream-only DEFLATE + CRC32 consumers (`tinfl` / `tdefl` / `mz_crc32`):**
   - `apps/shared_libs/fw_compress/src/fw_compress_abi.zig` and `ra8_vfs_compress_abi.zig` (`.raw` and `.zlib` buffer compress/decompress using caller scratch `k_ra8_compress_scratch_bytes = sizeof(tdefl_compressor)` = `319,352` B on 64-bit / `319,296` B on 32-bit ARM).
   - `apps/shared_libs/fw_unarch/src/unarch_gzip_abi.zig` (RFC 1952 gzip header/trailer parser + streaming `tinfl_decompress` + `mz_crc32` over `unarch_read_fn`).
   - Host/test consumers (`apps/host/cbz2jof`, `apps/shared_libs/fw_book`, `apps/shared_libs/fw_rabook_compile`, `apps/shared_libs/fw_rabook_import`, `tools/cache_bench`, `tools/rabook_imagepack`).

## Technical Blockers in Zig 0.17.0 Stdlib

1. **`std.compress.flate` has no ZIP archive container support:**
   - `std.compress.flate` only encodes/decodes raw DEFLATE, zlib (RFC 1950), and gzip (RFC 1952) streams; it provides no central-directory parser, entry lookup/stat, or `mz_zip_reader_*` equivalent for `epub`, `comic_cbz`, or `mdl`.
2. **`std.zip` is incompatible with freestanding RA8 firmware:**
   - `std.zip.Iterator.init(input: *std.Io.File.Reader)` hardcodes `*std.Io.File.Reader` (`seekTo` / `getSize`), whereas firmware consumers operate on caller seek+read callbacks (`m_pRead` / `unarch_read_fn`) over FAT/VFS, Octo-SPI, and memory buffers.
   - `std.zip.Entry.extractTo` declares `var extra_buf: [std.math.maxInt(u16)]u8 = undefined` (**64 KiB on the stack**), which overflows `ra8d2-ereader_ns`'s `2,200`-byte `STACK_BYTES` budget (`STACK_BYTES 2200`).
   - `std.zip` exposes no incremental pull-iterator equivalent to `mz_zip_reader_extract_iter_new` / `next` / `free` for bounded streaming of large in-chapter manga images, and `extractTo` carries an unimplemented `// TODO limit based on self.compressed_size`.
3. **`flate.Decompress` indirect mode requires a 64 KiB window vs `jof`'s 32 KiB ring:**
   - Measured sizes on Zig `0.17.0`: `@sizeOf(std.compress.flate.Decompress) = 3,384` B and `@sizeOf(std.compress.flate.Compress) = 230,096` B (+ `flate.max_window_len` = `65,536` B = `295,632` B < `319,352` B `tdefl_compressor`).
   - While `compress` and `unarch_gzip` *could* run in `flate.Decompress` direct mode (`buffer = &.{}` into `std.Io.Writer.fixed(out)`) and `flate.Compress`, `jof_abi.zig` wraps PNG IDAT output in a `32 KiB` ring (`k_jof_png_ring`), whereas `flate.Decompress.init` asserts `buffer.len >= flate.max_window_len` (`history_len * 2` = **64 KiB**) for indirect/ring decompression, doubling JOF PNG ring SRAM.

## Conclusion and Re-Evaluation Criteria (Zig >= 0.18)

**Retain `miniz` on Zig 0.17.0** and avoid splitting DEFLATE across two implementations (`flate` in `compress`/`unarch_gzip` + `miniz` in `epub`/`comic`/`jof`) while `miniz` remains in the firmware image and SBOM. Re-evaluate full removal when:
- Zig's stdlib (`std.zip` >= 0.18) supports generic seekable `*std.Io.Reader` inputs, bounded/caller-provided extra-field buffers (zero 64 KiB stack arrays), `compressed_size` bounds enforcement, and incremental pull-streaming decompression; OR a small first-party Zig ZIP central-directory/local-header parser + `std.compress.flate` replaces `mz_zip_reader_*` across `epub` and `comic_cbz` and JOF adopts a 64 KiB ring or direct chunk decode.
