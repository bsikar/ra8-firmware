//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const zd = @import("zig_deflate");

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

test "bidirectional interop: std.compress.flate.Compress decoded by zig_deflate" {
    const allocator = std.testing.allocator;
    const inflater = try allocator.create(zd.Inflater);
    defer allocator.destroy(inflater);

    const payload_len: usize = 50 * 1024;
    const payload = try allocator.alloc(u8, payload_len);
    defer allocator.free(payload);

    const sentence = "Bidirectional RFC 1951/1950/1952 interoperability between Zig std and zig_deflate! ";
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
