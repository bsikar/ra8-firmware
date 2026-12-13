//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `zig_deflate`: freestanding, zero-heap, bounded-memory
//! RFC 1951 DEFLATE (stored, fixed, dynamic Huffman), RFC 1950 zlib, RFC 1952 gzip,
//! IEEE CRC-32, Adler-32, and streaming ZIP reader/writer (RA8FW-1605).

pub const crc32 = @import("crc32.zig");
pub const adler32 = @import("adler32.zig");
pub const bits = @import("bits.zig");
pub const huffman = @import("huffman.zig");
pub const inflate = @import("inflate.zig");
pub const deflate = @import("deflate.zig");
pub const wrappers = @import("wrappers.zig");
pub const zip_format = @import("zip_format.zig");
pub const zip_reader = @import("zip_reader.zig");
pub const zip_writer = @import("zip_writer.zig");

// Top-level convenience aliases.
pub const Crc32 = crc32.Crc32;
pub const Adler32 = adler32.Adler32;
pub const Inflater = inflate.Inflater;
pub const Deflater = deflate.Deflater;
pub const DeflateOptions = deflate.Options;
pub const ZipReader = zip_reader.ZipReader;
pub const ZipWriter = zip_writer.ZipWriter;
pub const ZipEntryInfo = zip_format.EntryInfo;
pub const ZipMethod = zip_format.Method;
pub const ZipError = zip_format.ZipError;

pub const crc32Checksum = crc32.checksum;
pub const adler32Checksum = adler32.checksum;
pub const inflateSlice = inflate.inflateSlice;
pub const inflateSliceWith = inflate.inflateSliceWith;
pub const deflateSliceWith = deflate.deflateSliceWith;
pub const maxCompressedSize = deflate.maxCompressedSize;
pub const zlibCompressWith = wrappers.zlibCompressWith;
pub const zlibDecompressWith = wrappers.zlibDecompressWith;
pub const gzipCompressWith = wrappers.gzipCompressWith;
pub const gzipDecompressWith = wrappers.gzipDecompressWith;
