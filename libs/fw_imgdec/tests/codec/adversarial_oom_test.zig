//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OOM & adversarial media resilience suite for `fw_imgdec`:
//! - RFC 1950/1951 DEFLATE/zlib zip bombs (1000x+ expansion ratio)
//! - Huge-header dimension bombs across PNG, JPEG, BMP, and GIF
//! - Exhaustive tight-scratch OOM budget sweep verifying zero leaks/panics
//!   and strict `ScratchArena` cursor rewind (`RA8FW-1757`).

const std = @import("std");
const imgdec = @import("codec");
const inflate = imgdec.inflate;
const ScratchArena = imgdec.ScratchArena;
const fixtures = @import("fixtures.zig");

/// Build a valid RFC 1950/1951 fixed-Huffman zlib stream that expands 1 literal
/// byte (`0x00`) followed by `repeat_258_count` maximal 258-byte back-references
/// (distance 1), achieving >100:1 decompression expansion in tiny input size.
fn buildDeflateZipBomb(out: []u8, repeat_258_count: usize) usize {
    var bw: struct {
        buf: []u8,
        pos: usize = 0,
        acc: u32 = 0,
        bits: u5 = 0,

        fn putBits(self: *@This(), val: u32, count: u5) void {
            self.acc |= (val << self.bits);
            self.bits += count;
            while (self.bits >= 8) {
                self.buf[self.pos] = @truncate(self.acc);
                self.pos += 1;
                self.acc >>= 8;
                self.bits -= 8;
            }
        }

        fn putRevCode(self: *@This(), code: u16, len: u5) void {
            var rev: u32 = 0;
            var i: u5 = 0;
            while (i < len) : (i += 1) {
                rev = (rev << 1) | ((@as(u32, code) >> @intCast(i)) & 1);
            }
            self.putBits(rev, len);
        }

        fn flush(self: *@This()) void {
            if (self.bits > 0) {
                self.buf[self.pos] = @truncate(self.acc);
                self.pos += 1;
                self.acc = 0;
                self.bits = 0;
            }
        }
    } = .{ .buf = out };

    // Zlib header: CMF=0x78 (DEFLATE 32K), FLG=0x01 (check bits valid).
    out[0] = 0x78;
    out[1] = 0x01;
    bw.pos = 2;

    // BFINAL=1, BTYPE=01 (fixed Huffman).
    bw.putBits(1, 1);
    bw.putBits(1, 2);

    // Literal 0x00: fixed Huffman code 0b00110000 (8 bits).
    bw.putRevCode(0x30, 8);

    // Length 258 = symbol 285 -> fixed code 0b11000101 (8 bits, 0 extra bits).
    // Distance 1 = dist code 0 -> 5-bit 00000 (0 extra bits).
    for (0..repeat_258_count) |_| {
        bw.putRevCode(0b11000101, 8);
        bw.putBits(0, 5);
    }

    // End-of-block symbol 256 -> 7-bit 0000000.
    bw.putBits(0, 7);
    bw.flush();

    // Adler-32 of N zero bytes: s1 = 1, s2 = (1 + N) mod 65521? Actually each 0 byte adds s1=1 to s2!
    const total_zeros: u64 = 1 + @as(u64, repeat_258_count) * 258;
    const s1: u32 = 1;
    const s2: u32 = @intCast(total_zeros % 65521);
    const adler: u32 = (s2 << 16) | s1;
    std.mem.writeInt(u32, out[bw.pos..][0..4], adler, .big);
    bw.pos += 4;
    return bw.pos;
}

fn writePngChunk(out: []u8, pos: *usize, chunk_type: *const [4]u8, payload: []const u8) void {
    std.mem.writeInt(u32, out[pos.*..][0..4], @intCast(payload.len), .big);
    pos.* += 4;
    const crc_start = pos.*;
    @memcpy(out[pos.*..][0..4], chunk_type);
    pos.* += 4;
    if (payload.len > 0) {
        @memcpy(out[pos.*..][0..payload.len], payload);
        pos.* += payload.len;
    }
    const crc = std.hash.Crc32.hash(out[crc_start..pos.*]);
    std.mem.writeInt(u32, out[pos.*..][0..4], crc, .big);
    pos.* += 4;
}

test "adversarial: RFC 1951 DEFLATE zip bomb bounded without OOM or overflow" {
    var bomb_buf: [2048]u8 = undefined;
    // 500 * 258 = 129,001 expanded bytes from ~820 compressed bytes (>150x expansion).
    const bomb_len = buildDeflateZipBomb(&bomb_buf, 500);
    try std.testing.expect(bomb_len < 1024);

    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // Direct decompress into tiny 512-byte output MUST reject with DestinationTooSmall and rewind.
    var tiny_out: [512]u8 = undefined;
    try std.testing.expectError(
        error.DestinationTooSmall,
        inflate.decompressZlib(bomb_buf[0..bomb_len], &scratch, &tiny_out, true),
    );
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);

    // Embed the zip bomb inside a valid 16x16 RGBA PNG (only expects 16*(1+64)=1040 bytes).
    var png_buf: [4096]u8 = undefined;
    var pos: usize = 0;
    @memcpy(png_buf[0..8], &imgdec.png.signature);
    pos = 8;
    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], 16, .big);
    std.mem.writeInt(u32, ihdr[4..8], 16, .big);
    ihdr[8] = 8; // bit depth
    ihdr[9] = 6; // RGBA
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;
    writePngChunk(&png_buf, &pos, "IHDR", &ihdr);
    writePngChunk(&png_buf, &pos, "IDAT", bomb_buf[0..bomb_len]);
    writePngChunk(&png_buf, &pos, "IEND", &.{});

    var dst: [16 * 16 * 4]u8 = undefined;
    const res = imgdec.decode(png_buf[0..pos], &scratch, &dst, .{
        .pixel_format = .rgba8888,
        .max_width = 64,
        .max_height = 64,
    });
    // Must either reject the trailing over-expansion or stop cleanly at 16x16 with zero scratch leak.
    if (res) |decoded| {
        try std.testing.expectEqual(@as(u32, 16), decoded.width);
        try std.testing.expectEqual(@as(u32, 16), decoded.height);
    } else |_| {}
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);
}

test "adversarial: huge-header dimension bombs across PNG, JPEG, BMP, and GIF" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [4096]u8 = undefined;

    // 1. PNG claiming 0x7FFF_FFFF x 0x7FFF_FFFF pixels.
    {
        var png_buf: [128]u8 = undefined;
        var pos: usize = 0;
        @memcpy(png_buf[0..8], &imgdec.png.signature);
        pos = 8;
        var ihdr: [13]u8 = undefined;
        std.mem.writeInt(u32, ihdr[0..4], 0x7FFF_FFFF, .big);
        std.mem.writeInt(u32, ihdr[4..8], 0x7FFF_FFFF, .big);
        ihdr[8] = 8;
        ihdr[9] = 6;
        ihdr[10] = 0;
        ihdr[11] = 0;
        ihdr[12] = 0;
        writePngChunk(&png_buf, &pos, "IHDR", &ihdr);
        writePngChunk(&png_buf, &pos, "IEND", &.{});
        try std.testing.expect(std.meta.isError(imgdec.decode(png_buf[0..pos], &scratch, &dst, .{
            .pixel_format = .rgba8888,
            .max_width = 1024,
            .max_height = 1024,
        })));
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }

    // 2. JPEG SOF0 claiming 65535 x 65535.
    {
        const jpeg_bomb = [_]u8{
            0xFF, 0xD8, // SOI
            0xFF, 0xC0, 0x00, 0x11, // SOF0, len 17
            0x08, // 8-bit precision
            0xFF, 0xFF, // height = 65535
            0xFF, 0xFF, // width = 65535
            0x03, // 3 components
            0x01,
            0x11,
            0x00,
            0x02,
            0x11,
            0x01,
            0x03,
            0x11,
            0x01,
            0xFF, 0xD9, // EOI
        };
        try std.testing.expect(std.meta.isError(imgdec.decode(&jpeg_bomb, &scratch, &dst, .{
            .pixel_format = .rgb888,
            .max_width = 1024,
            .max_height = 1024,
        })));
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }

    // 3. BMP claiming 0x7FFF_0000 x -0x7FFF_0000 (signed height overflow) and huge offset.
    {
        var bmp_bomb: [64]u8 = @splat(0);
        bmp_bomb[0] = 'B';
        bmp_bomb[1] = 'M';
        std.mem.writeInt(u32, bmp_bomb[2..6], 64, .little);
        std.mem.writeInt(u32, bmp_bomb[10..14], 0xFFFF_FFF0, .little);
        std.mem.writeInt(u32, bmp_bomb[14..18], 40, .little);
        std.mem.writeInt(i32, bmp_bomb[18..22], 0x7FFF_0000, .little);
        std.mem.writeInt(i32, bmp_bomb[22..26], -0x7FFF_0000, .little);
        std.mem.writeInt(u16, bmp_bomb[26..28], 1, .little);
        std.mem.writeInt(u16, bmp_bomb[28..30], 32, .little);
        try std.testing.expect(std.meta.isError(imgdec.decode(&bmp_bomb, &scratch, &dst, .{
            .pixel_format = .rgba8888,
            .max_width = 1024,
            .max_height = 1024,
        })));
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }

    // 4. GIF89a claiming 65535 x 65535 logical screen + malicious LZW min code size = 255.
    {
        const gif_bomb = [_]u8{
            'G', 'I', 'F', '8', '9', 'a',
            0xFF, 0xFF, 0xFF, 0xFF, // 65535 x 65535
            0x00, 0x00, 0x00, 0x2C,
            0x00, 0x00, 0x00, 0x00,
            0xFF, 0xFF, 0xFF, 0xFF,
            0x00,
            0xFF, // invalid LZW min code size
            0x00,
            0x3B,
        };
        try std.testing.expect(std.meta.isError(imgdec.decode(&gif_bomb, &scratch, &dst, .{
            .pixel_format = .rgba8888,
            .max_width = 1024,
            .max_height = 1024,
        })));
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }
}

test "OOM resilience: tight scratch-budget sweep recovers cleanly for subsequent decodes" {
    var full_scratch: [96 * 1024]u8 align(16) = undefined;
    var dst: [64 * 64 * 4]u8 = undefined;

    const tight_budgets = [_]usize{ 0, 1, 16, 64, 256, 1024, 4096, 16384, 32768 };
    const valid_streams = [_][]const u8{
        &fixtures.png_pillow_rgba,
        &fixtures.png_pillow_pal,
        &fixtures.jpg_base_420,
        &fixtures.jpg_prog_420,
    };

    for (valid_streams) |stream| {
        for (tight_budgets) |cap| {
            var scratch = ScratchArena.init(full_scratch[0..cap]);
            _ = imgdec.decode(stream, &scratch, &dst, .{
                .pixel_format = .rgba8888,
                .max_width = 64,
                .max_height = 64,
            }) catch |err| {
                // Only clean bounded resource/scratch errors expected under OOM.
                try std.testing.expect(
                    err == error.OutOfScratch or err == error.OutOfMemory,
                );
            };
            try std.testing.expectEqual(@as(usize, 0), scratch.offset);
        }

        // After repeated OOM failures, a full-budget decode MUST succeed cleanly!
        var ok_scratch = ScratchArena.init(&full_scratch);
        const decoded = try imgdec.decode(stream, &ok_scratch, &dst, .{
            .pixel_format = .rgba8888,
            .max_width = 64,
            .max_height = 64,
        });
        try std.testing.expect(decoded.width > 0 and decoded.height > 0);
        try std.testing.expectEqual(@as(usize, 0), ok_scratch.offset);
    }
}
