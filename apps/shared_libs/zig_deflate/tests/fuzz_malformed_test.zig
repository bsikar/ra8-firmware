//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const zd = @import("zig_deflate");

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
