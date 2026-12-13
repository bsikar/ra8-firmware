//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");
const inflate = imgdec.inflate;
const ScratchArena = imgdec.ScratchArena;
const fixtures = @import("fixtures.zig");

fn adler32(bytes: []const u8) u32 {
    var s1: u32 = 1;
    var s2: u32 = 0;
    for (bytes) |b| {
        s1 = (s1 + b) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    return (s2 << 16) | s1;
}

fn buildZlibStored(payload: []const u8, out: []u8) usize {
    var p: usize = 0;
    out[p] = 0x78;
    out[p + 1] = 0x01;
    p += 2;
    // BFINAL=1, BTYPE=00
    out[p] = 0x01;
    p += 1;
    const len: u16 = @intCast(payload.len);
    const nlen: u16 = ~len;
    out[p] = @truncate(len);
    out[p + 1] = @truncate(len >> 8);
    out[p + 2] = @truncate(nlen);
    out[p + 3] = @truncate(nlen >> 8);
    p += 4;
    @memcpy(out[p .. p + payload.len], payload);
    p += payload.len;
    const chk = adler32(payload);
    out[p] = @truncate(chk >> 24);
    out[p + 1] = @truncate(chk >> 16);
    out[p + 2] = @truncate(chk >> 8);
    out[p + 3] = @truncate(chk);
    p += 4;
    return p;
}

test "inflate stored zlib block and Adler-32 check" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    const msg = "Hello freestanding Zig RFC 1950/1951 stored block!";
    var zbuf: [128]u8 = undefined;
    const zlen = buildZlibStored(msg, &zbuf);

    var out: [128]u8 = undefined;
    const n = try inflate.decompressZlib(zbuf[0..zlen], &scratch, &out, true);
    try std.testing.expectEqualSlices(u8, msg, out[0..n]);

    // Corrupt Adler-32 fails when verify_adler32=true, succeeds when false.
    zbuf[zlen - 1] ^= 0x01;
    try std.testing.expectError(error.CorruptData, inflate.decompressZlib(zbuf[0..zlen], &scratch, &out, true));
    const n2 = try inflate.decompressZlib(zbuf[0..zlen], &scratch, &out, false);
    try std.testing.expectEqualSlices(u8, msg, out[0..n2]);
}

test "inflate dynamic Huffman zlib fixture (whole and 1-byte chunk streaming)" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    var out: [1024]u8 = undefined;
    const n = try inflate.decompressZlib(&fixtures.zlib_dynamic_compressed, &scratch, &out, true);
    try std.testing.expectEqualSlices(u8, &fixtures.zlib_dynamic_expected, out[0..n]);

    // Stream 1 byte at a time through ChunkSource to stress chunk boundaries.
    const OneByteSource = struct {
        data: []const u8,
        idx: usize = 0,
        fn nextFn(ctx: ?*anyopaque) imgdec.DecodeError!?[]const u8 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (self.idx >= self.data.len) return null;
            const s = self.data[self.idx .. self.idx + 1];
            self.idx += 1;
            return s;
        }
    };

    var src_ctx = OneByteSource{ .data = &fixtures.zlib_dynamic_compressed };
    const m = scratch.mark();
    defer scratch.rewind(m);
    const inf = try inflate.Inflater.initZlib(
        &scratch,
        .{ .ctx = &src_ctx, .next_chunk = OneByteSource.nextFn },
        true,
    );

    var out2: [1024]u8 = undefined;
    var pos: usize = 0;
    while (true) {
        // Pull odd small output sizes (7 bytes at a time).
        const want = @min(@as(usize, 7), out2.len - pos);
        const got = try inf.read(out2[pos .. pos + want]);
        if (got == 0) break;
        pos += got;
    }
    try std.testing.expectEqualSlices(u8, &fixtures.zlib_dynamic_expected, out2[0..pos]);
}

test "inflate fixed Huffman with overlapping RLE backreference" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // Raw DEFLATE fixed Huffman:
    // BFINAL=1 (1), BTYPE=01 (01) -> bits: 1, 1, 0 (LSB first)
    // Literal 'A' (65): fixed code 65+48=113 (0b01110001, 8 bits MSB-first)
    // Length 10 (sym 264 -> code 0b0001000, 7 bits MSB-first, 0 extra)
    // Distance 1 (sym 0 -> code 0b00000, 5 bits MSB-first, 0 extra)
    // EOB (sym 256 -> code 0b0000000, 7 bits MSB-first)
    // Pack LSB-first:
    // 1, 1, 0 | 0,1,1,1,0,0,0,1 | 0,0,0,1,0,0,0 | 0,0,0,0,0 | 0,0,0,0,0,0,0
    var bits: u64 = 0;
    var nbits: u6 = 0;
    const push = struct {
        fn lsb(b: *u64, n: *u6, val: u32, count: u5) void {
            b.* |= @as(u64, val) << n.*;
            n.* += count;
        }
        fn msb(b: *u64, n: *u6, val: u32, count: u5) void {
            var i: u5 = count;
            while (i > 0) {
                i -= 1;
                const bit: u32 = (val >> i) & 1;
                lsb(b, n, bit, 1);
            }
        }
    };
    push.lsb(&bits, &nbits, 1, 1); // BFINAL=1
    push.lsb(&bits, &nbits, 1, 2); // BTYPE=1 (fixed)
    push.msb(&bits, &nbits, 65 + 48, 8); // 'A'
    push.msb(&bits, &nbits, 264 - 256, 7); // len=10
    push.msb(&bits, &nbits, 0, 5); // dist=1
    push.msb(&bits, &nbits, 0, 7); // EOB

    const byte_len = (nbits + 7) / 8;
    var raw: [8]u8 = @splat(0);
    for (0..byte_len) |i| {
        raw[i] = @truncate(bits >> @intCast(i * 8));
    }

    var slice_src = inflate.SliceSource{ .data = raw[0..byte_len] };
    const m = scratch.mark();
    defer scratch.rewind(m);
    const inf = try inflate.Inflater.initRaw(&scratch, slice_src.source());
    var out: [32]u8 = undefined;
    const got = try inf.read(&out);
    try std.testing.expectEqual(@as(usize, 11), got);
    try std.testing.expectEqualSlices(u8, "AAAAAAAAAAA", out[0..got]);
    try std.testing.expectEqual(@as(usize, 0), try inf.read(&out));
}

test "inflate rejects corrupt headers, bad BTYPE, bad NLEN, truncated stream, and tiny scratch" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var out: [64]u8 = undefined;

    // Bad zlib checksum (CMF/FLG % 31 != 0)
    try std.testing.expectError(error.CorruptData, inflate.decompressZlib(&.{ 0x78, 0x00 }, &scratch, &out, true));
    // Preset dictionary FDICT=1
    try std.testing.expectError(error.UnsupportedFormat, inflate.decompressZlib(&.{ 0x78, 0xBB }, &scratch, &out, true));
    // Invalid BTYPE=3
    try std.testing.expectError(error.CorruptData, inflate.decompressZlib(&.{ 0x78, 0x01, 0x07 }, &scratch, &out, true));
    // Stored block with bad NLEN
    try std.testing.expectError(error.CorruptData, inflate.decompressZlib(&.{ 0x78, 0x01, 0x01, 0x02, 0x00, 0x00, 0x00, 'a', 'b' }, &scratch, &out, true));
    // Truncated stream
    try std.testing.expectError(error.TruncatedData, inflate.decompressZlib(&.{0x78}, &scratch, &out, true));
    // Insufficient scratch (< sizeof(Inflater))
    var tiny_buf: [64]u8 = undefined;
    var tiny = ScratchArena.init(&tiny_buf);
    try std.testing.expectError(error.OutOfScratch, inflate.decompressZlib(&fixtures.zlib_dynamic_compressed, &tiny, &out, true));
}
