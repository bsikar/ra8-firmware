<!--
Copyright (c) 2026 Brighton Sikarskie
SPDX-License-Identifier: MIT
-->

# `fw_deflate` (RA8FW-1605)

Freestanding-capable, zero-heap, bounded-memory first-party Zig 0.17.0 implementation of:

- **IEEE 802.3 CRC-32** (`src/crc32.zig`) -- 1 KiB comptime table, streaming + one-shot
- **RFC 1950 Adler-32** (`src/adler32.zig`) -- streaming + one-shot
- **RFC 1951 DEFLATE Decompressor** (`src/inflate.zig`) -- streaming state machine with 32 KiB ring window (~35 KiB total footprint), supporting stored (`BTYPE=00`), fixed Huffman (`BTYPE=01`), and dynamic Huffman (`BTYPE=10`) blocks
- **RFC 1951 DEFLATE Compressor** (`src/deflate.zig`) -- bounded LZ77 hash-chain matcher (full 32 KiB sliding history, ~180 KiB footprint vs miniz's ~319 KiB), automatic smallest-block selection across stored, fixed Huffman, and length-limited canonical dynamic Huffman
- **RFC 1950 zlib & RFC 1952 gzip wrappers** (`src/wrappers.zig`)
- **Streaming ZIP Reader & Writer** (`src/zip_format.zig`, `src/zip_reader.zig`, `src/zip_writer.zig`) -- zero-heap EOCD locator, streaming Central Directory iterator, STORE & DEFLATE extraction with CRC-32 + zip-bomb size verification, and streaming Data Descriptor (`GP bit 3`) writer

## Building & Testing

```sh
cd apps/shared_libs/fw_deflate
zig build test
zig build -Dtarget=thumb-freestanding-eabi -Dcpu=cortex_m85 -Doptimize=ReleaseSmall
```
