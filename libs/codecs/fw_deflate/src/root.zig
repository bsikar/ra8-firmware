//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `fw_deflate`: freestanding, zero-heap, bounded-memory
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

test {
    _ = crc32;
    _ = adler32;
    _ = bits;
    _ = huffman;
    _ = inflate;
    _ = deflate;
    _ = wrappers;
    _ = zip_format;
    _ = zip_reader;
    _ = zip_writer;
}

const std = @import("std");
const zd = @This();

// ---- Inlined from tests/checksum.zig ----

test "crc32 standard IEEE 802.3 vectors" {
    try std.testing.expectEqual(@as(u32, 0x0000_0000), zd.crc32Checksum(""));
    try std.testing.expectEqual(@as(u32, 0xCBF4_3926), zd.crc32Checksum("123456789"));
    try std.testing.expectEqual(@as(u32, 0xE8B7_BE43), zd.crc32Checksum("a"));
    try std.testing.expectEqual(@as(u32, 0x414F_A339), zd.crc32Checksum("The quick brown fox jumps over the lazy dog"));
}

test "crc32 streaming matches one-shot across arbitrary chunk sizes" {
    var payload: [1024]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @truncate(i *% 73 +% 19);
    }
    const expected = zd.crc32Checksum(&payload);

    const chunk_sizes = [_]usize{ 1, 2, 3, 7, 13, 64, 255, 1024 };
    for (chunk_sizes) |chunk| {
        var crc = zd.Crc32.init();
        var off: usize = 0;
        while (off < payload.len) {
            const end = @min(off + chunk, payload.len);
            crc.update(payload[off..end]);
            off = end;
        }
        try std.testing.expectEqual(expected, crc.final());
    }

    // Verify reset works cleanly.
    var reused = zd.Crc32.init();
    reused.update("garbage");
    reused.reset();
    reused.update("123456789");
    try std.testing.expectEqual(@as(u32, 0xCBF4_3926), reused.final());
}

test "adler32 RFC 1950 vectors and NMAX boundary" {
    try std.testing.expectEqual(@as(u32, 0x0000_0001), zd.adler32Checksum(""));
    try std.testing.expectEqual(@as(u32, 0x11E6_0398), zd.adler32Checksum("Wikipedia"));
    try std.testing.expectEqual(@as(u32, 0x091E_01DE), zd.adler32Checksum("123456789"));

    // Multi-NMAX (> 5552 bytes) streaming vs one-shot.
    var big: [12000]u8 = undefined;
    for (&big, 0..) |*b, i| {
        b.* = @truncate((i *% 31) ^ 0xA5);
    }
    const expected = zd.adler32Checksum(&big);

    var a = zd.Adler32.init();
    var off: usize = 0;
    while (off < big.len) {
        const end = @min(off + 137, big.len);
        a.update(big[off..end]);
        off = end;
    }
    try std.testing.expectEqual(expected, a.final());
}

// ---- Inlined from tests/huffman.zig ----

test "length and distance encoding tables cover full RFC 1951 ranges" {
    for (3..259) |len_usize| {
        const len: u16 = @intCast(len_usize);
        const enc = huffman.encodeLength(len);
        try std.testing.expect(enc.sym >= 257 and enc.sym <= 285);
        const idx = enc.sym - 257;
        try std.testing.expectEqual(huffman.len_extra[idx], enc.extra_bits);
        try std.testing.expectEqual(len, huffman.len_base[idx] + enc.extra_val);
        const limit: u32 = @as(u32, 1) << enc.extra_bits;
        try std.testing.expect(enc.extra_val < limit);
    }

    for (1..32769) |dist_usize| {
        const dist: u16 = @intCast(dist_usize);
        const enc = huffman.encodeDistance(dist);
        try std.testing.expect(enc.sym <= 29);
        try std.testing.expectEqual(huffman.dist_extra[enc.sym], enc.extra_bits);
        try std.testing.expectEqual(dist, huffman.dist_base[enc.sym] + enc.extra_val);
        const limit: u32 = @as(u32, 1) << enc.extra_bits;
        try std.testing.expect(enc.extra_val < limit);
    }
}

test "decode table rejects oversubscribed and incomplete trees" {
    var tbl: huffman.LitLenTable = .{};

    // Oversubscribed: three codes of length 1 (Kraft sum = 3/2 > 1).
    const over = [_]u8{ 1, 1, 1 };
    try std.testing.expectError(error.OversubscribedTree, tbl.build(&over, false));

    // Incomplete: two codes of length 2 (Kraft sum = 2/4 < 1).
    const under = [_]u8{ 2, 2 };
    try std.testing.expectError(error.IncompleteTree, tbl.build(&under, false));

    // Empty rejected when allow_empty == false, accepted when allow_empty == true.
    const empty = [_]u8{ 0, 0, 0 };
    try std.testing.expectError(error.IncompleteTree, tbl.build(&empty, false));
    var dtbl: huffman.DistTable = .{};
    try dtbl.build(&empty, true);
    try std.testing.expectEqual(huffman.DecodeResult.invalid, dtbl.decodePeek(0, 8));

    // Single code of length 1 is valid; bit 0 decodes sym 0, bit 1 is invalid.
    const single = [_]u8{1};
    try dtbl.build(&single, true);
    try std.testing.expectEqual(huffman.DecodeResult.need_more_bits, dtbl.decodePeek(0, 0));
    const ok = dtbl.decodePeek(0, 1);
    try std.testing.expectEqual(@as(u16, 0), ok.ok.sym);
    try std.testing.expectEqual(@as(u5, 1), ok.ok.bits);
    try std.testing.expectEqual(huffman.DecodeResult.invalid, dtbl.decodePeek(1, 1));
}

test "length-limited Huffman handles Fibonacci distributions exceeding 15 and 7 bits" {
    // 25 symbols with Fibonacci weights would produce depth 24 without clamping.
    var lit_freqs: [huffman.max_active_litlen_syms]u32 = @splat(0);
    var a: u32 = 1;
    var b: u32 = 1;
    for (0..25) |i| {
        lit_freqs[i] = a;
        const next = a + b;
        a = b;
        b = next;
    }

    var lit_lens: [huffman.max_active_litlen_syms]u8 = @splat(0);
    huffman.buildCodeLengths(huffman.max_active_litlen_syms, &lit_freqs, &lit_lens, huffman.max_code_bits);

    var lit_codes: [huffman.max_active_litlen_syms]u16 = @splat(0);
    huffman.assignCanonicalCodes(huffman.max_code_bits, &lit_lens, &lit_codes);

    // Must satisfy exact Kraft equality and build without error.
    var tbl: huffman.LitLenTable = .{};
    try tbl.build(&lit_lens, false);

    // Every active symbol must round-trip through decodePeek (including slow path > 9 bits).
    for (0..25) |sym| {
        const len = lit_lens[sym];
        try std.testing.expect(len >= 1 and len <= huffman.max_code_bits);
        const code = lit_codes[sym];
        // Truncated bits must request more bits.
        if (len > 1) {
            const partial_mask: u32 = (@as(u32, 1) << @intCast(len - 1)) - 1;
            try std.testing.expectEqual(
                huffman.DecodeResult.need_more_bits,
                tbl.decodePeek(code & partial_mask, @intCast(len - 1)),
            );
        }
        const dec = tbl.decodePeek(code, @intCast(len));
        try std.testing.expectEqual(@as(u16, @intCast(sym)), dec.ok.sym);
        try std.testing.expectEqual(@as(u5, @intCast(len)), dec.ok.bits);
    }

    // Same stress test for code-length alphabet capped at 7 bits (all 19 symbols).
    var cl_freqs: [huffman.max_cl_syms]u32 = @splat(0);
    a = 1;
    b = 1;
    for (0..huffman.max_cl_syms) |i| {
        cl_freqs[i] = a;
        const next = a + b;
        a = b;
        b = next;
    }
    var cl_lens: [huffman.max_cl_syms]u8 = @splat(0);
    huffman.buildCodeLengths(huffman.max_cl_syms, &cl_freqs, &cl_lens, huffman.max_cl_bits);
    var cl_codes: [huffman.max_cl_syms]u16 = @splat(0);
    huffman.assignCanonicalCodes(huffman.max_cl_bits, &cl_lens, &cl_codes);

    var cl_tbl: huffman.CodeLenTable = .{};
    try cl_tbl.build(&cl_lens, false);
    for (0..huffman.max_cl_syms) |sym| {
        const len = cl_lens[sym];
        try std.testing.expect(len >= 1 and len <= huffman.max_cl_bits);
        const dec = cl_tbl.decodePeek(cl_codes[sym], @intCast(len));
        try std.testing.expectEqual(@as(u16, @intCast(sym)), dec.ok.sym);
        try std.testing.expectEqual(@as(u5, @intCast(len)), dec.ok.bits);
    }
}

test "bit reader/writer LSB roundtrip and byte alignment" {
    var storage: [64]u8 = undefined;
    var bw = bits.BitWriter.init(&storage);
    try bw.writeBits(0b101, 3);
    try bw.writeBits(0x123, 9);
    try bw.alignToByte();
    try bw.writeBytesAligned("ABCD");
    const n = try bw.finish();
    try std.testing.expectEqual(@as(usize, 6), n);

    var br = bits.BitReader.init();
    var pos: usize = 0;
    try std.testing.expectEqual(@as(?u32, 0b101), br.readBits(storage[0..n], &pos, 3));
    try std.testing.expectEqual(@as(?u32, 0x123), br.readBits(storage[0..n], &pos, 9));
    br.alignToByte();
    var out: [4]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 4), br.readAlignedBytes(storage[0..n], &pos, &out));
    try std.testing.expectEqualStrings("ABCD", &out);
}

// ---- Inlined from tests/inflate_deflate.zig ----

fn stdInflateVerify(container: std.compress.flate.Container, compressed: []const u8, expected: []const u8) !void {
    var in_reader: std.Io.Reader = .fixed(compressed);
    var window: [std.compress.flate.max_window_len]u8 = undefined;
    var decomp = std.compress.flate.Decompress.init(&in_reader, container, &window);

    const out = try std.testing.allocator.alloc(u8, expected.len + 64);
    defer std.testing.allocator.free(out);

    var out_writer: std.Io.Writer = .fixed(out);
    const n = try decomp.reader.streamRemaining(&out_writer);
    try std.testing.expectEqual(expected.len, n);
    try std.testing.expectEqualSlices(u8, expected, out[0..n]);
}

test "raw deflate roundtrip across all block modes and levels" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    const samples = [_][]const u8{
        "",
        "A",
        "AB",
        "ABC",
        "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
        "Hello, RA8 embedded world! Hello, RA8 embedded world! Hello, RA8 embedded world!",
        "The quick brown fox jumps over the lazy dog. 0123456789 !@#$%^&*()",
    };

    const modes = [_]zd.deflate.BlockMode{ .auto, .stored_only, .fixed_only, .dynamic_only };
    const levels = [_]zd.deflate.Level{ .store, .fast, .default, .best };

    var comp_buf: [4096]u8 = undefined;
    var out_buf: [4096]u8 = undefined;

    for (samples) |sample| {
        for (modes) |mode| {
            for (levels) |level| {
                const comp_len = try zd.deflateSliceWith(deflater, sample, &comp_buf, .{
                    .level = level,
                    .block_mode = mode,
                });

                // Exact-size output buffer must succeed cleanly without NeedOutput.
                const exact_dst = out_buf[0..sample.len];
                const inf = try zd.inflateSliceWith(inflater, comp_buf[0..comp_len], exact_dst);
                try std.testing.expectEqual(sample.len, inf.written);
                try std.testing.expectEqual(comp_len, inf.consumed);
                try std.testing.expectEqualSlices(u8, sample, exact_dst);

                // Cross-verify against Zig std.compress.flate.Decompress!
                try stdInflateVerify(.raw, comp_buf[0..comp_len], sample);
            }
        }
    }
}

test "large multi-block 32 KiB window wraparound and overlapping RLE distances" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    // 96 KiB payload combining repetitive patterns, 32 KiB far matches, and PRNG noise.
    const total_len: usize = 96 * 1024;
    const payload = try allocator.alloc(u8, total_len);
    defer allocator.free(payload);

    // Region 0..16K: repeating phrase (RLE + short matches)
    const phrase = "RA8D2 Cortex-M85 Helium EPUB reader DEFLATE engine! ";
    for (0..16384) |i| payload[i] = phrase[i % phrase.len];
    // Region 16K..32K: high-entropy noise (triggers stored fallback in auto mode)
    var prng = std.Random.DefaultPrng.init(0xC0FFEE_1605);
    prng.random().bytes(payload[16384..32768]);
    // Region 32K..48K: exact copy of 0..16K (forces exact 32768-byte distance matches!)
    @memcpy(payload[32768..49152], payload[0..16384]);
    // Region 48K..64K: periodic runs with stride 1, 2, 3, 7
    @memset(payload[49152..53248], 0x5A);
    for (53248..57344) |i| payload[i] = @intCast(i % 2);
    for (57344..61440) |i| payload[i] = @intCast(i % 3);
    for (61440..65536) |i| payload[i] = @intCast(i % 7);
    // Region 64K..96K: structured XML-like text
    const xml_snip = "<p class=\"chapter\">First-party Zig DEFLATE replaces miniz cleanly.</p>\n";
    for (65536..total_len) |i| payload[i] = xml_snip[(i - 65536) % xml_snip.len];

    const comp_buf = try allocator.alloc(u8, zd.maxCompressedSize(total_len) + 4096);
    defer allocator.free(comp_buf);
    const out_buf = try allocator.alloc(u8, total_len);
    defer allocator.free(out_buf);

    for ([_]zd.deflate.BlockMode{ .auto, .stored_only, .fixed_only, .dynamic_only }) |mode| {
        const comp_len = try zd.deflateSliceWith(deflater, payload, comp_buf, .{
            .level = .default,
            .block_mode = mode,
        });
        if (mode == .auto) {
            // Confirm genuine compression ratio on mixed payload.
            try std.testing.expect(comp_len < total_len / 2);
        }

        const res = try zd.inflateSliceWith(inflater, comp_buf[0..comp_len], out_buf);
        try std.testing.expectEqual(total_len, res.written);
        try std.testing.expectEqualSlices(u8, payload, out_buf);

        try stdInflateVerify(.raw, comp_buf[0..comp_len], payload);
    }
}

test "streaming 1-byte input and 1-byte output inflate across stored, fixed, and dynamic blocks" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    var payload: [5000]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = if (i < 1500) @intCast('a' + (i % 5)) else @truncate((i *% 17) ^ 0x3C);
    }

    var comp_buf: [8192]u8 = undefined;
    var out_buf: [5000]u8 = undefined;

    for ([_]zd.deflate.BlockMode{ .stored_only, .fixed_only, .dynamic_only, .auto }) |mode| {
        const comp_len = try zd.deflateSliceWith(deflater, &payload, &comp_buf, .{
            .level = .best,
            .block_mode = mode,
        });

        inflater.initInPlace();
        var in_pos: usize = 0;
        var out_pos: usize = 0;
        var guard: usize = 0;
        while (guard < 200_000) : (guard += 1) {
            const in_end = @min(in_pos + 1, comp_len);
            const out_end = @min(out_pos + 1, out_buf.len);
            const res = try inflater.step(comp_buf[in_pos..in_end], out_buf[out_pos..out_end]);
            in_pos += res.consumed;
            out_pos += res.written;
            if (res.status == .done) break;
        }
        try std.testing.expectEqual(payload.len, out_pos);
        try std.testing.expectEqual(comp_len, in_pos);
        try std.testing.expectEqualSlices(u8, &payload, &out_buf);
    }
}

test "streaming Deflater.update + finish with irregular chunk sizes" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    const total_len: usize = 70_000;
    const payload = try allocator.alloc(u8, total_len);
    defer allocator.free(payload);
    for (payload, 0..) |*b, i| {
        b.* = @truncate((i / 3) *% 13 +% (i % 11));
    }

    const comp_buf = try allocator.alloc(u8, zd.maxCompressedSize(total_len) + 32768);
    defer allocator.free(comp_buf);

    deflater.initInPlace(.{ .level = .default, .block_mode = .auto });
    const chunks = [_]usize{ 1, 7, 17, 131, 4099, 19997, 30000 };
    var in_off: usize = 0;
    var comp_off: usize = 0;
    var cidx: usize = 0;
    while (in_off < total_len) : (cidx += 1) {
        const take = @min(chunks[cidx % chunks.len], total_len - in_off);
        const w = try deflater.update(payload[in_off .. in_off + take], comp_buf[comp_off..]);
        comp_off += w;
        in_off += take;
    }
    comp_off += try deflater.finish(comp_buf[comp_off..]);

    const out_buf = try allocator.alloc(u8, total_len);
    defer allocator.free(out_buf);
    const res = try zd.inflateSliceWith(inflater, comp_buf[0..comp_off], out_buf);
    try std.testing.expectEqual(total_len, res.written);
    try std.testing.expectEqualSlices(u8, payload, out_buf);
    try stdInflateVerify(.raw, comp_buf[0..comp_off], payload);
}

test "zlib and gzip wrappers roundtrip, std interop, optional gzip fields, and error detection" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    const text = "Zlib and Gzip wrapper verification payload! Repeated repeated repeated repeated 1234567890.";
    var zbuf: [512]u8 = undefined;
    var gbuf: [512]u8 = undefined;
    var out: [512]u8 = undefined;

    // Zlib roundtrip + std interop.
    const zlen = try zd.zlibCompressWith(deflater, text, &zbuf, .{ .level = .default });
    const zres = try zd.zlibDecompressWith(inflater, zbuf[0..zlen], &out);
    try std.testing.expectEqual(text.len, zres.written);
    try std.testing.expectEqual(zlen, zres.consumed);
    try std.testing.expectEqualStrings(text, out[0..zres.written]);
    try stdInflateVerify(.zlib, zbuf[0..zlen], text);

    // Corrupt Adler32 must fail.
    zbuf[zlen - 1] ^= 0x01;
    try std.testing.expectError(error.Adler32Mismatch, zd.zlibDecompressWith(inflater, zbuf[0..zlen], &out));
    zbuf[zlen - 1] ^= 0x01;

    // Corrupt zlib header check bits must fail.
    zbuf[1] ^= 0x01;
    try std.testing.expectError(error.InvalidZlibHeader, zd.zlibDecompressWith(inflater, zbuf[0..zlen], &out));

    // Gzip roundtrip + std interop.
    const glen = try zd.gzipCompressWith(deflater, text, &gbuf, .{ .level = .best });
    const gres = try zd.gzipDecompressWith(inflater, gbuf[0..glen], &out);
    try std.testing.expectEqual(text.len, gres.written);
    try std.testing.expectEqual(glen, gres.consumed);
    try std.testing.expectEqualStrings(text, out[0..gres.written]);
    try stdInflateVerify(.gzip, gbuf[0..glen], text);

    // Corrupt CRC32 & ISIZE must fail.
    gbuf[glen - 8] ^= 0x80;
    try std.testing.expectError(error.Crc32Mismatch, zd.gzipDecompressWith(inflater, gbuf[0..glen], &out));
    gbuf[glen - 8] ^= 0x80;
    gbuf[glen - 1] ^= 0x01;
    try std.testing.expectError(error.SizeMismatch, zd.gzipDecompressWith(inflater, gbuf[0..glen], &out));

    // Craft a gzip member with FEXTRA + FNAME + FCOMMENT + FHCRC.
    var raw_comp: [256]u8 = undefined;
    const raw_len = try zd.deflateSliceWith(deflater, text, &raw_comp, .{});
    var full_gz: [512]u8 = undefined;
    var p: usize = 0;
    full_gz[p..][0..10].* = .{ 0x1F, 0x8B, 0x08, 0x02 | 0x04 | 0x08 | 0x10, 1, 2, 3, 4, 0, 3 };
    p += 10;
    // FEXTRA: xlen=3, data="XYZ"
    std.mem.writeInt(u16, full_gz[p..][0..2], 3, .little);
    p += 2;
    @memcpy(full_gz[p .. p + 3], "XYZ");
    p += 3;
    // FNAME: "book.txt\0"
    @memcpy(full_gz[p .. p + 9], "book.txt\x00");
    p += 9;
    // FCOMMENT: "ok\0"
    @memcpy(full_gz[p .. p + 3], "ok\x00");
    p += 3;
    // FHCRC
    const hcrc: u16 = @truncate(zd.crc32Checksum(full_gz[0..p]));
    std.mem.writeInt(u16, full_gz[p..][0..2], hcrc, .little);
    p += 2;
    // Body + trailer
    @memcpy(full_gz[p .. p + raw_len], raw_comp[0..raw_len]);
    p += raw_len;
    std.mem.writeInt(u32, full_gz[p..][0..4], zd.crc32Checksum(text), .little);
    p += 4;
    std.mem.writeInt(u32, full_gz[p..][0..4], @intCast(text.len), .little);
    p += 4;

    const full_res = try zd.gzipDecompressWith(inflater, full_gz[0..p], &out);
    try std.testing.expectEqualStrings(text, out[0..full_res.written]);

    // Bad FHCRC must fail cleanly.
    full_gz[10 + 2 + 3 + 9 + 3] ^= 0xFF;
    try std.testing.expectError(error.HeaderCrcMismatch, zd.gzipDecompressWith(inflater, full_gz[0..p], &out));
}

test "bidirectional interop: std.compress.flate.Compress decoded by fw_deflate" {
    const allocator = std.testing.allocator;
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    const payload_len: usize = 50 * 1024;
    const payload = try allocator.alloc(u8, payload_len);
    defer allocator.free(payload);

    const sentence = "Bidirectional RFC 1951/1950/1952 interoperability between Zig std and fw_deflate! ";
    for (0..36 * 1024) |i| payload[i] = sentence[i % sentence.len];
    var prng = std.Random.DefaultPrng.init(0xABCD_1605);
    prng.random().bytes(payload[36 * 1024 .. 42 * 1024]);
    @memcpy(payload[42 * 1024 .. payload_len], payload[0 .. 8 * 1024]);

    const comp_buf = try allocator.alloc(u8, payload_len + 8192);
    defer allocator.free(comp_buf);
    const out_buf = try allocator.alloc(u8, payload_len);
    defer allocator.free(out_buf);
    const hist_buf = try allocator.alloc(u8, std.compress.flate.max_window_len);
    defer allocator.free(hist_buf);

    const containers = [_]std.compress.flate.Container{ .raw, .zlib, .gzip };
    for (containers) |container| {
        var out_w: std.Io.Writer = .fixed(comp_buf);
        const compressor = try allocator.create(std.compress.flate.Compress);
        defer allocator.destroy(compressor);
        compressor.* = try std.compress.flate.Compress.init(&out_w, hist_buf, container, .default);
        try compressor.writer.writeAll(payload);
        try compressor.finish();
        const compressed = out_w.buffered();

        switch (container) {
            .raw => {
                const res = try zd.inflateSliceWith(inflater, compressed, out_buf);
                try std.testing.expectEqual(payload_len, res.written);
                try std.testing.expectEqualSlices(u8, payload, out_buf);
            },
            .zlib => {
                const res = try zd.zlibDecompressWith(inflater, compressed, out_buf);
                try std.testing.expectEqual(payload_len, res.written);
                try std.testing.expectEqualSlices(u8, payload, out_buf);
            },
            .gzip => {
                const res = try zd.gzipDecompressWith(inflater, compressed, out_buf);
                try std.testing.expectEqual(payload_len, res.written);
                try std.testing.expectEqualSlices(u8, payload, out_buf);
            },
        }
    }
}

// ---- Inlined from tests/zip.zig ----

const ChunkedReadMedia = struct {
    bytes: []const u8,
    max_chunk: usize,
    read_calls: usize = 0,

    fn media(self: *ChunkedReadMedia) zd.zip_reader.Media {
        return .{
            .ctx = @ptrCast(self),
            .read_fn = readFn,
            .size = self.bytes.len,
        };
    }

    fn readFn(ctx: ?*anyopaque, offset: u64, dst: []u8) zd.zip_format.IoError!usize {
        const self: *ChunkedReadMedia = @ptrCast(@alignCast(ctx orelse return error.IoFailed));
        self.read_calls += 1;
        if (offset >= self.bytes.len) return 0;
        const off: usize = @intCast(offset);
        const take = @min(@min(self.bytes.len - off, dst.len), self.max_chunk);
        @memcpy(dst[0..take], self.bytes[off .. off + take]);
        return take;
    }
};

const CollectSink = struct {
    buf: []u8,
    pos: usize = 0,
    calls: usize = 0,

    fn sinkFn(ctx: ?*anyopaque, chunk: []const u8) zd.zip_format.IoError!void {
        const self: *CollectSink = @ptrCast(@alignCast(ctx orelse return error.IoFailed));
        self.calls += 1;
        if (chunk.len > self.buf.len - self.pos) return error.IoFailed;
        @memcpy(self.buf[self.pos .. self.pos + chunk.len], chunk);
        self.pos += chunk.len;
    }
};

test "empty ZIP archive with comment roundtrip" {
    var archive_buf: [256]u8 = undefined;
    var cd_scratch: [256]u8 = undefined;
    var sink = zd.zip_writer.SliceSink.init(&archive_buf);
    var writer = zd.ZipWriter.init(sink.sink(), &cd_scratch);

    const total = try writer.finish("RA8 empty zip comment");
    try std.testing.expectEqual(@as(u64, 22 + "RA8 empty zip comment".len), total);

    var sm = zd.zip_reader.SliceMedia.init(sink.written());
    var tail: [128]u8 = undefined;
    const reader = try zd.ZipReader.open(sm.media(), &tail);
    try std.testing.expectEqual(@as(u16, 0), reader.entryCount());
    try std.testing.expectEqual(@as(u16, "RA8 empty zip comment".len), reader.comment_len);

    var name_buf: [64]u8 = undefined;
    var it = reader.iterate();
    try std.testing.expectEqual(@as(?zd.ZipEntryInfo, null), try it.next(&name_buf));
}

test "multi-entry ZIP writer + streaming reader (STORE, DEFLATE, auto, directory, large wrap)" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    const big_chapter = try allocator.alloc(u8, 48 * 1024);
    defer allocator.free(big_chapter);
    const line = "<p>Chapter 1: Streaming EPUB reader over zero-heap Zig DEFLATE.</p>\n";
    for (big_chapter, 0..) |*b, i| b.* = line[i % line.len];

    var random_blob: [256]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(0x1605_BEEF);
    prng.random().bytes(&random_blob);

    const archive_buf = try allocator.alloc(u8, 128 * 1024);
    defer allocator.free(archive_buf);
    const comp_scratch = try allocator.alloc(u8, 64 * 1024);
    defer allocator.free(comp_scratch);
    var cd_scratch: [4096]u8 = undefined;

    var sink = zd.zip_writer.SliceSink.init(archive_buf);
    var writer = zd.ZipWriter.init(sink.sink(), &cd_scratch);

    // 0: EPUB mimetype (must be STORED)
    try writer.addEntry("mimetype", "application/epub+zip", .{ .compression = .store }, null, &.{});
    // 1: Directory entry
    try writer.addEntry("OEBPS/", "", .{ .compression = .store }, null, &.{});
    // 2: Large compressible XHTML chapter (DEFLATE)
    try writer.addEntry("OEBPS/ch1.xhtml", big_chapter, .{ .compression = .deflate }, deflater, comp_scratch);
    // 3: High-entropy blob in auto mode (should auto-select STORE)
    try writer.addEntry("OEBPS/noise.bin", &random_blob, .{ .compression = .auto }, deflater, comp_scratch);
    // 4: Pure streaming DEFLATE entry with Data Descriptor (GP bit 3)
    try writer.beginStreamingEntry("OEBPS/streamed.txt", .{ .compression = .deflate }, deflater);
    const stream_unit = "Streaming chunk A! Streaming chunk B! Streaming chunk C! ";
    var stream_text_buf: [stream_unit.len * 40]u8 = undefined;
    for (0..40) |k| @memcpy(stream_text_buf[k * stream_unit.len .. (k + 1) * stream_unit.len], stream_unit);
    const stream_text: []const u8 = &stream_text_buf;
    var off: usize = 0;
    while (off < stream_text.len) {
        const end = @min(off + 113, stream_text.len);
        try writer.writeStreamingChunk(stream_text[off..end], comp_scratch);
        off = end;
    }
    try writer.endStreamingEntry(comp_scratch);

    _ = try writer.finish("ra8-epub-test");
    const zip_bytes = sink.written();

    // Read back using tiny 7-byte short-read media callback!
    var chunked = ChunkedReadMedia{ .bytes = zip_bytes, .max_chunk = 7 };
    var tail: [128]u8 = undefined;
    const reader = try zd.ZipReader.open(chunked.media(), &tail);
    try std.testing.expectEqual(@as(u16, 5), reader.entryCount());
    try std.testing.expect(chunked.read_calls > 1);

    var name_buf: [256]u8 = undefined;
    var io_buf: [64]u8 = undefined;

    // Verify entry 0 (mimetype)
    const e0 = (try reader.findEntry("mimetype", &name_buf)).?;
    try std.testing.expectEqual(zd.ZipMethod.store, e0.method);
    var mime_out: [64]u8 = undefined;
    const mime_len = try reader.extractToSlice(&e0, &mime_out, &io_buf, inflater);
    try std.testing.expectEqualStrings("application/epub+zip", mime_out[0..mime_len]);

    // Verify entry 1 (directory)
    const e1 = try reader.entryAt(1, &name_buf);
    try std.testing.expect(e1.isDirectory());

    // Verify entry 2 (large 48 KiB DEFLATE chapter via extractStreaming with small 37-byte out_buf)
    const e2 = (try reader.findEntry("OEBPS/ch1.xhtml", &name_buf)).?;
    try std.testing.expectEqual(zd.ZipMethod.deflate, e2.method);
    try std.testing.expect(e2.compressed_size < e2.uncompressed_size / 10);

    const ch_out = try allocator.alloc(u8, big_chapter.len);
    defer allocator.free(ch_out);
    var collect = CollectSink{ .buf = ch_out };
    var tiny_out: [37]u8 = undefined;
    const streamed_n = try reader.extractStreaming(&e2, &io_buf, &tiny_out, inflater, @ptrCast(&collect), CollectSink.sinkFn);
    try std.testing.expectEqual(@as(u64, big_chapter.len), streamed_n);
    try std.testing.expect(collect.calls > 100);
    try std.testing.expectEqualSlices(u8, big_chapter, ch_out);

    // Verify entry 3 (noise auto-selected STORE)
    const e3 = (try reader.findEntry("OEBPS/noise.bin", &name_buf)).?;
    try std.testing.expectEqual(zd.ZipMethod.store, e3.method);
    var noise_out: [256]u8 = undefined;
    const noise_len = try reader.extractToSlice(&e3, &noise_out, &io_buf, inflater);
    try std.testing.expectEqualSlices(u8, &random_blob, noise_out[0..noise_len]);

    // Verify entry 4 (streaming Data Descriptor entry)
    const e4 = (try reader.findEntry("OEBPS/streamed.txt", &name_buf)).?;
    try std.testing.expect(e4.hasDataDescriptor());
    try std.testing.expectEqual(zd.ZipMethod.deflate, e4.method);
    const s_out = try allocator.alloc(u8, stream_text.len);
    defer allocator.free(s_out);
    const s_len = try reader.extractToSlice(&e4, s_out, &io_buf, inflater);
    try std.testing.expectEqualStrings(stream_text, s_out[0..s_len]);
}

test "ZIP reader rejects corrupted CRC, zip-bomb size lie, encrypted flag, and bad signatures" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    var archive_buf: [4096]u8 = undefined;
    var comp_scratch: [1024]u8 = undefined;
    var cd_scratch: [512]u8 = undefined;

    var sink = zd.zip_writer.SliceSink.init(&archive_buf);
    var writer = zd.ZipWriter.init(sink.sink(), &cd_scratch);
    const payload_unit = "Verify CRC and size bomb defenses!";
    var payload_buf: [payload_unit.len * 8]u8 = undefined;
    for (0..8) |k| @memcpy(payload_buf[k * payload_unit.len .. (k + 1) * payload_unit.len], payload_unit);
    const payload: []const u8 = &payload_buf;
    try writer.addEntry("test.txt", payload, .{ .compression = .deflate }, deflater, &comp_scratch);
    _ = try writer.finish("");

    var mutable_zip: [4096]u8 = undefined;
    const zip_len = sink.written().len;
    @memcpy(mutable_zip[0..zip_len], sink.written());

    var tail: [128]u8 = undefined;
    var name_buf: [64]u8 = undefined;
    var io_buf: [64]u8 = undefined;
    var out_buf: [1024]u8 = undefined;

    // 1. Corrupt CRC32 in both LFH and CD -> Crc32Mismatch.
    {
        var copy = mutable_zip;
        var sm = zd.zip_reader.SliceMedia.init(copy[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        var e = try r.entryAt(0, &name_buf);
        const bad_crc = e.crc32 ^ 0xDEAD_BEEF;
        std.mem.writeInt(u32, copy[14..18], bad_crc, .little);
        e.crc32 = bad_crc;
        try std.testing.expectError(error.Crc32Mismatch, r.extractToSlice(&e, &out_buf, &io_buf, inflater));
    }

    // 2. Zip-bomb lie: declare uncompressed_size smaller than actual inflated stream -> SizeMismatch.
    {
        var copy = mutable_zip;
        var sm = zd.zip_reader.SliceMedia.init(copy[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        var e = try r.entryAt(0, &name_buf);
        e.uncompressed_size = 10;
        std.mem.writeInt(u32, copy[22..26], 10, .little);
        try std.testing.expectError(error.SizeMismatch, r.extractToSlice(&e, &out_buf, &io_buf, inflater));
    }

    // 3. OutputTooSmall when dst < uncompressed_size.
    {
        var sm = zd.zip_reader.SliceMedia.init(mutable_zip[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        const e = try r.entryAt(0, &name_buf);
        try std.testing.expectError(error.OutputTooSmall, r.extractToSlice(&e, out_buf[0..10], &io_buf, inflater));
    }

    // 4. Encrypted flag rejected.
    {
        var sm = zd.zip_reader.SliceMedia.init(mutable_zip[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        var e = try r.entryAt(0, &name_buf);
        e.flags |= zd.zip_format.Flags.encrypted;
        try std.testing.expectError(error.EncryptedUnsupported, r.extractToSlice(&e, &out_buf, &io_buf, inflater));
    }

    // 5. Unsupported method rejected.
    {
        var copy = mutable_zip;
        var sm = zd.zip_reader.SliceMedia.init(copy[0..zip_len]);
        const r = try zd.ZipReader.open(sm.media(), &tail);
        var e = try r.entryAt(0, &name_buf);
        e.method = @fromBackingInt(@intCast(14)); // LZMA
        std.mem.writeInt(u16, copy[8..10], 14, .little);
        try std.testing.expectError(error.UnsupportedMethod, r.extractToSlice(&e, &out_buf, &io_buf, inflater));
    }

    // 6. Missing EOCD rejected.
    {
        var garbage: [64]u8 = @splat(0x42);
        var sm = zd.zip_reader.SliceMedia.init(&garbage);
        try std.testing.expectError(error.EocdNotFound, zd.ZipReader.open(sm.media(), &tail));
    }
}

test "zip SliceMedia and SliceSink reject misaligned opaque ctx" {
    var raw: [64]u8 align(16) = @splat(0);
    var dst: [8]u8 = @splat(0);
    var sm = zd.zip_reader.SliceMedia.init(&dst);
    var ss = zd.zip_writer.SliceSink.init(&dst);
    try std.testing.expectError(error.IoFailed, sm.media().read_fn(@ptrCast(&raw[1]), 0, &dst));
    try std.testing.expectError(error.IoFailed, ss.sink().write_fn(@ptrCast(&raw[1]), &dst));
}

// ---- Inlined from tests/fuzz_malformed.zig ----

test "malformed RFC 1951 bitstreams return exact errors without panicking" {
    const allocator = std.testing.allocator;
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);
    var out: [512]u8 = undefined;

    // 1. Reserved block type BTYPE=11 (bfinal=1, btype=3 => 0b111 = 0x07).
    try std.testing.expectError(error.InvalidBlockType, zd.inflateSliceWith(inflater, &.{0x07}, &out));

    // 2. Stored block with mismatched NLEN.
    try std.testing.expectError(
        error.StoredLengthMismatch,
        zd.inflateSliceWith(inflater, &.{ 0x01, 0x03, 0x00, 0x00, 0x00, 'a', 'b', 'c' }, &out),
    );

    // 3. Truncated stored block payload.
    try std.testing.expectError(
        error.UnexpectedEof,
        zd.inflateSliceWith(inflater, &.{ 0x01, 0x05, 0x00, 0xFA, 0xFF, 'a', 'b' }, &out),
    );

    // 4. Dynamic header with HLIT > 286 (hlit_raw = 30 => 287).
    // bfinal=1, btype=2 (0b101), hlit_raw=30 (0b11110), hdist_raw=0, hclen_raw=0.
    var bad_hlit: [8]u8 = undefined;
    var bw = zd.bits.BitWriter.init(&bad_hlit);
    try bw.writeBits(0b101, 3);
    try bw.writeBits(30, 5);
    try bw.writeBits(0, 5);
    try bw.writeBits(0, 4);
    const bad_hlit_n = try bw.finish();
    try std.testing.expectError(
        error.InvalidDynamicHeader,
        zd.inflateSliceWith(inflater, bad_hlit[0..bad_hlit_n], &out),
    );

    // 5. Fixed Huffman block with out-of-window back-reference at position 0 (len=3, dist=1).
    // bfinal=1, btype=1 (0b011); sym 257 in fixed table is 7-bit code 0b0000001 -> reversed 0b1000000;
    // dist 0 is 5-bit 0b00000.
    var bad_dist: [8]u8 = undefined;
    bw = zd.bits.BitWriter.init(&bad_dist);
    try bw.writeBits(0b011, 3);
    try bw.writeBits(zd.bits.reverseBits(1, 7), 7);
    try bw.writeBits(0, 5);
    const bad_dist_n = try bw.finish();
    try std.testing.expectError(
        error.InvalidDistance,
        zd.inflateSliceWith(inflater, bad_dist[0..bad_dist_n], &out),
    );

    // 6. Fixed Huffman block with reserved distance symbol 30 (5-bit 0b11110 -> reversed 0b01111).
    var bad_dist_sym: [8]u8 = undefined;
    bw = zd.bits.BitWriter.init(&bad_dist_sym);
    try bw.writeBits(0b011, 3);
    // Emit one literal 'A' (65 => 8-bit 0x30+65 = 0x71) first so window_filled == 1.
    try bw.writeBits(zd.bits.reverseBits(0x30 + 'A', 8), 8);
    try bw.writeBits(zd.bits.reverseBits(1, 7), 7); // sym 257 (len 3)
    try bw.writeBits(zd.bits.reverseBits(30, 5), 5); // reserved dist sym 30
    const bad_dist_sym_n = try bw.finish();
    try std.testing.expectError(
        error.InvalidDistance,
        zd.inflateSliceWith(inflater, bad_dist_sym[0..bad_dist_sym_n], &out),
    );
}

test "deterministic fuzzing of inflate, zlib, and gzip on random and mutated inputs" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    const seed_unit = "Fuzz seed text for DEFLATE/zlib/gzip mutation testing! ";
    var seed_buf: [seed_unit.len * 10]u8 = undefined;
    for (0..10) |k| @memcpy(seed_buf[k * seed_unit.len .. (k + 1) * seed_unit.len], seed_unit);
    const seed_plain: []const u8 = &seed_buf;
    var valid_raw: [1024]u8 = undefined;
    var valid_zlib: [1024]u8 = undefined;
    var valid_gzip: [1024]u8 = undefined;
    const raw_len = try zd.deflateSliceWith(deflater, seed_plain, &valid_raw, .{ .block_mode = .dynamic_only });
    const zlib_len = try zd.zlibCompressWith(deflater, seed_plain, &valid_zlib, .{ .block_mode = .dynamic_only });
    const gzip_len = try zd.gzipCompressWith(deflater, seed_plain, &valid_gzip, .{ .block_mode = .dynamic_only });

    var prng = std.Random.DefaultPrng.init(0xF00D_1605_2026);
    const rng = prng.random();

    var mut_buf: [1024]u8 = undefined;
    var out_buf: [2048]u8 = undefined;

    // 600 pure-random raw DEFLATE inputs + 600 mutated valid dynamic DEFLATE inputs.
    for (0..600) |i| {
        const len = rng.intRangeAtMost(usize, 0, 256);
        rng.bytes(mut_buf[0..len]);
        _ = zd.inflateSliceWith(inflater, mut_buf[0..len], &out_buf) catch {};

        // Streaming 5-byte chunks on random input.
        inflater.initInPlace();
        var pos: usize = 0;
        var steps: usize = 0;
        while (pos < len and steps < 512) : (steps += 1) {
            const end = @min(pos + 5, len);
            const r = inflater.step(mut_buf[pos..end], out_buf[0..64]) catch break;
            pos += r.consumed;
            if (r.status == .done) break;
            if (r.consumed == 0 and r.written == 0 and r.status == .need_input) break;
        }

        // Mutated valid dynamic DEFLATE stream.
        const cut = if (i % 3 == 0) rng.intRangeAtMost(usize, 0, raw_len) else raw_len;
        @memcpy(mut_buf[0..cut], valid_raw[0..cut]);
        if (cut > 0) {
            const flips = rng.intRangeAtMost(usize, 1, 4);
            for (0..flips) |_| {
                const idx = rng.intRangeLessThan(usize, 0, cut);
                mut_buf[idx] ^= @as(u8, 1) << rng.int(u3);
            }
        }
        _ = zd.inflateSliceWith(inflater, mut_buf[0..cut], &out_buf) catch {};
    }

    // 400 mutated zlib + 400 mutated gzip inputs.
    for (0..400) |_| {
        const zcut = rng.intRangeAtMost(usize, 0, zlib_len);
        @memcpy(mut_buf[0..zcut], valid_zlib[0..zcut]);
        if (zcut > 0) mut_buf[rng.intRangeLessThan(usize, 0, zcut)] ^= rng.int(u8);
        _ = zd.zlibDecompressWith(inflater, mut_buf[0..zcut], &out_buf) catch {};

        const gcut = rng.intRangeAtMost(usize, 0, gzip_len);
        @memcpy(mut_buf[0..gcut], valid_gzip[0..gcut]);
        if (gcut > 0) mut_buf[rng.intRangeLessThan(usize, 0, gcut)] ^= rng.int(u8);
        _ = zd.gzipDecompressWith(inflater, mut_buf[0..gcut], &out_buf) catch {};
    }
}

test "deterministic fuzzing of ZipReader on random and mutated archives" {
    const allocator = std.testing.allocator;
    const deflater = try allocator.create(zd.Deflater);
    defer allocator.destroy(deflater);
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    var base_zip: [4096]u8 = undefined;
    var comp_scratch: [1024]u8 = undefined;
    var cd_scratch: [512]u8 = undefined;
    var sink = zd.zip_writer.SliceSink.init(&base_zip);
    var writer = zd.ZipWriter.init(sink.sink(), &cd_scratch);
    try writer.addEntry("a.txt", "hello store", .{ .compression = .store }, null, &.{});
    const b_unit = "hello deflate! ";
    var b_buf: [b_unit.len * 12]u8 = undefined;
    for (0..12) |k| @memcpy(b_buf[k * b_unit.len .. (k + 1) * b_unit.len], b_unit);
    try writer.addEntry("b.txt", &b_buf, .{ .compression = .deflate }, deflater, &comp_scratch);
    try writer.beginStreamingEntry("c.txt", .{ .compression = .deflate }, deflater);
    const c_unit = "streamed data descriptor entry ";
    var c_buf: [c_unit.len * 5]u8 = undefined;
    for (0..5) |k| @memcpy(c_buf[k * c_unit.len .. (k + 1) * c_unit.len], c_unit);
    try writer.writeStreamingChunk(&c_buf, &comp_scratch);
    try writer.endStreamingEntry(&comp_scratch);
    _ = try writer.finish("fuzz-comment");
    const zip_len = sink.written().len;

    var prng = std.Random.DefaultPrng.init(0x517_1605);
    const rng = prng.random();
    var mut_zip: [4096]u8 = undefined;
    var tail: [256]u8 = undefined;
    var name_buf: [128]u8 = undefined;
    var io_buf: [64]u8 = undefined;
    var out_buf: [1024]u8 = undefined;

    for (0..500) |i| {
        const len = if (i % 4 == 0)
            rng.intRangeAtMost(usize, 0, 256)
        else
            rng.intRangeAtMost(usize, 0, zip_len);

        if (i % 4 == 0) {
            rng.bytes(mut_zip[0..len]);
        } else {
            @memcpy(mut_zip[0..len], base_zip[0..len]);
            if (len > 0) {
                const flips = rng.intRangeAtMost(usize, 1, 5);
                for (0..flips) |_| {
                    mut_zip[rng.intRangeLessThan(usize, 0, len)] ^= rng.int(u8);
                }
            }
        }

        var sm = zd.zip_reader.SliceMedia.init(mut_zip[0..len]);
        const reader = zd.ZipReader.open(sm.media(), &tail) catch continue;
        var it = reader.iterate();
        var count: usize = 0;
        while (count < 16) : (count += 1) {
            const maybe_e = it.next(&name_buf) catch break;
            const e = maybe_e orelse break;
            _ = reader.extractToSlice(&e, &out_buf, &io_buf, inflater) catch {};
        }
    }
}
