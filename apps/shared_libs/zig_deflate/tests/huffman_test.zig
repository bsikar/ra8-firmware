//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const zd = @import("zig_deflate");
const huffman = zd.huffman;
const bits = zd.bits;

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
