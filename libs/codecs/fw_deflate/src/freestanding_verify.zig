//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding ARM Cortex-M85 compilation probe forcing full codegen of every
//! `fw_deflate` module (CRC32, Adler32, Inflater, Deflater, Zlib/Gzip,
//! ZipReader, ZipWriter) for `thumb-freestanding-eabihf` with zero libc/OS deps.

const zd = @import("root.zig");

fn probeCrc32(ptr: [*]const u8, len: usize) u32 {
    return zd.crc32Checksum(ptr[0..len]);
}

fn probeAdler32(ptr: [*]const u8, len: usize) u32 {
    return zd.adler32Checksum(ptr[0..len]);
}

fn probeInflate(
    inflater: *zd.Inflater,
    src: [*]const u8,
    src_len: usize,
    dst: [*]u8,
    dst_len: usize,
    out_written: *usize,
) i32 {
    const res = zd.inflateSliceWith(inflater, src[0..src_len], dst[0..dst_len]) catch return -1;
    out_written.* = res.written;
    return 0;
}

fn probeDeflate(
    deflater: *zd.Deflater,
    src: [*]const u8,
    src_len: usize,
    dst: [*]u8,
    dst_len: usize,
    out_written: *usize,
) i32 {
    const n = zd.deflateSliceWith(deflater, src[0..src_len], dst[0..dst_len], .{}) catch return -1;
    out_written.* = n;
    return 0;
}

fn probeZlibGzip(
    deflater: *zd.Deflater,
    inflater: *zd.Inflater,
    src: [*]const u8,
    src_len: usize,
    tmp: [*]u8,
    tmp_len: usize,
    dst: [*]u8,
    dst_len: usize,
) i32 {
    const zn = zd.zlibCompressWith(deflater, src[0..src_len], tmp[0..tmp_len], .{}) catch return -1;
    _ = zd.zlibDecompressWith(inflater, tmp[0..zn], dst[0..dst_len]) catch return -2;
    const gn = zd.gzipCompressWith(deflater, src[0..src_len], tmp[0..tmp_len], .{}) catch return -3;
    _ = zd.gzipDecompressWith(inflater, tmp[0..gn], dst[0..dst_len]) catch return -4;
    return 0;
}

fn probeZipRoundtrip(
    deflater: *zd.Deflater,
    inflater: *zd.Inflater,
    buf: [*]u8,
    buf_len: usize,
    scratch: [*]u8,
    scratch_len: usize,
) i32 {
    if (scratch_len < 1024) return -1;
    var sink = zd.zip_writer.SliceSink.init(buf[0..buf_len]);
    var writer = zd.ZipWriter.init(sink.sink(), scratch[0..256]);
    writer.addEntry("a.txt", "hello", .{ .compression = .deflate }, deflater, scratch[256..512]) catch return -2;
    _ = writer.finish("") catch return -3;

    var media = zd.zip_reader.SliceMedia.init(sink.written());
    const reader = zd.ZipReader.open(media.media(), scratch[0..256]) catch return -4;
    const entry = (reader.findEntry("a.txt", scratch[256..384]) catch return -5) orelse return -6;
    _ = reader.extractToSlice(&entry, scratch[512..768], scratch[384..512], inflater) catch return -7;
    return 0;
}

/// Permanent bare-metal linker `_start` entry point for Cortex-M85 freestanding
/// codegen verification (`zig build freestanding-check`).
fn probeEntry(
    deflater: *zd.Deflater,
    inflater: *zd.Inflater,
    src: [*]const u8,
    src_len: usize,
    tmp: [*]u8,
    tmp_len: usize,
    dst: [*]u8,
    dst_len: usize,
    scratch: [*]u8,
    scratch_len: usize,
) callconv(.c) u32 {
    var written: usize = 0;
    var acc: u32 = probeCrc32(src, src_len) ^ probeAdler32(src, src_len);
    acc ^= @bitCast(probeDeflate(deflater, src, src_len, tmp, tmp_len, &written));
    acc ^= @bitCast(probeInflate(inflater, tmp, written, dst, dst_len, &written));
    acc ^= @bitCast(probeZlibGzip(deflater, inflater, src, src_len, tmp, tmp_len, dst, dst_len));
    acc ^= @bitCast(probeZipRoundtrip(deflater, inflater, dst, dst_len, scratch, scratch_len));
    return acc ^ @as(u32, @truncate(written));
}

comptime {
    @export(&probeEntry, .{ .name = "_start" });
}
