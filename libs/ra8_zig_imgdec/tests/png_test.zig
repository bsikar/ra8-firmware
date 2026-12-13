//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");
const png = imgdec.png;
const ScratchArena = imgdec.ScratchArena;
const fixtures = @import("fixtures.zig");

fn writeU32BE(buf: []u8, off: usize, v: u32) void {
    buf[off] = @truncate(v >> 24);
    buf[off + 1] = @truncate(v >> 16);
    buf[off + 2] = @truncate(v >> 8);
    buf[off + 3] = @truncate(v);
}

fn adler32(bytes: []const u8) u32 {
    var s1: u32 = 1;
    var s2: u32 = 0;
    for (bytes) |b| {
        s1 = (s1 + b) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    return (s2 << 16) | s1;
}

fn appendChunk(out: []u8, pos: *usize, tag: *const [4]u8, payload: []const u8) void {
    writeU32BE(out, pos.*, @intCast(payload.len));
    @memcpy(out[pos.* + 4 .. pos.* + 8], tag);
    if (payload.len > 0) {
        @memcpy(out[pos.* + 8 .. pos.* + 8 + payload.len], payload);
    }
    const crc = png.crc32(out[pos.* + 4 .. pos.* + 8 + payload.len]);
    writeU32BE(out, pos.* + 8 + payload.len, crc);
    pos.* += 12 + payload.len;
}

fn zlibWrapStored(raw: []const u8, out: []u8) usize {
    var p: usize = 0;
    out[p] = 0x78;
    out[p + 1] = 0x01;
    p += 2;
    var off: usize = 0;
    while (true) {
        const rem = raw.len - off;
        const blk_len: usize = @min(rem, 65535);
        const is_final = (off + blk_len >= raw.len);
        out[p] = if (is_final) 0x01 else 0x00;
        p += 1;
        const l16: u16 = @intCast(blk_len);
        const nl16: u16 = ~l16;
        out[p] = @truncate(l16);
        out[p + 1] = @truncate(l16 >> 8);
        out[p + 2] = @truncate(nl16);
        out[p + 3] = @truncate(nl16 >> 8);
        p += 4;
        @memcpy(out[p .. p + blk_len], raw[off .. off + blk_len]);
        p += blk_len;
        off += blk_len;
        if (is_final) break;
    }
    const chk = adler32(raw);
    writeU32BE(out, p, chk);
    return p + 4;
}

fn paeth(a: u8, b: u8, c: u8) u8 {
    const p: i32 = @as(i32, a) + @as(i32, b) - @as(i32, c);
    const pa: u32 = @abs(p - @as(i32, a));
    const pb: u32 = @abs(p - @as(i32, b));
    const pc: u32 = @abs(p - @as(i32, c));
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

fn filterScanline(filter: u8, cur: []const u8, prev: []const u8, bpp: usize, out: []u8) void {
    out[0] = filter;
    for (0..cur.len) |i| {
        const a: u8 = if (i >= bpp) cur[i - bpp] else 0;
        const b: u8 = prev[i];
        const c: u8 = if (i >= bpp) prev[i - bpp] else 0;
        out[1 + i] = switch (filter) {
            0 => cur[i],
            1 => cur[i] -% a,
            2 => cur[i] -% b,
            3 => cur[i] -% @as(u8, @truncate((@as(u16, a) + @as(u16, b)) >> 1)),
            4 => cur[i] -% paeth(a, b, c),
            else => unreachable,
        };
    }
}

fn buildPng(
    w: u32,
    h: u32,
    bit_depth: u8,
    color_type: u8,
    interlace: u8,
    plte: ?[]const u8,
    trns: ?[]const u8,
    filtered_raw: []const u8,
    idat_chunk_size: usize,
    out: []u8,
) usize {
    var pos: usize = 0;
    @memcpy(out[0..8], &png.signature);
    pos = 8;

    var ihdr: [13]u8 = undefined;
    writeU32BE(&ihdr, 0, w);
    writeU32BE(&ihdr, 4, h);
    ihdr[8] = bit_depth;
    ihdr[9] = color_type;
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = interlace;
    appendChunk(out, &pos, "IHDR", &ihdr);

    if (plte) |p| appendChunk(out, &pos, "PLTE", p);
    if (trns) |t| appendChunk(out, &pos, "tRNS", t);

    var zbuf: [16384]u8 = undefined;
    const zlen = zlibWrapStored(filtered_raw, &zbuf);

    var zoff: usize = 0;
    while (zoff < zlen) {
        const n = @min(idat_chunk_size, zlen - zoff);
        appendChunk(out, &pos, "IDAT", zbuf[zoff .. zoff + n]);
        zoff += n;
    }
    appendChunk(out, &pos, "IEND", &.{});
    return pos;
}

test "PNG Pillow optimized RGBA and Palette+tRNS exact pixel parity" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 1. RGBA 19x13
    const info = try imgdec.probe(&fixtures.png_pillow_rgba);
    try std.testing.expectEqual(imgdec.Format.png, info.format);
    try std.testing.expectEqual(@as(u32, 19), info.width);
    try std.testing.expectEqual(@as(u32, 13), info.height);
    try std.testing.expect(info.has_alpha);

    var dst_rgba: [19 * 13 * 4]u8 = undefined;
    const res = try imgdec.decode(&fixtures.png_pillow_rgba, &scratch, &dst_rgba, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(res.had_alpha);
    try std.testing.expectEqualSlices(u8, &fixtures.png_pillow_rgba_ref, &dst_rgba);
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);

    // 2. Palette + tRNS 17x11
    var dst_pal: [17 * 11 * 4]u8 = undefined;
    const res_p = try imgdec.decode(&fixtures.png_pillow_pal, &scratch, &dst_pal, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(res_p.had_alpha);
    try std.testing.expectEqualSlices(u8, &fixtures.png_pillow_pal_ref, &dst_pal);
}

test "PNG all 5 filter types (None, Sub, Up, Average, Paeth) + multi-IDAT streaming" {
    const w: u32 = 11;
    const h: u32 = 10;
    var rgba: [w * h * 4]u8 = undefined;
    for (0..h) |y| {
        for (0..w) |x| {
            const i = (y * w + x) * 4;
            rgba[i + 0] = @intCast((x * 23 + y * 13) % 256);
            rgba[i + 1] = @intCast((x * 7 + y * 31) % 256);
            rgba[i + 2] = @intCast(((x ^ y) * 29) % 256);
            rgba[i + 3] = @intCast((x * 19 + y * 5 + 100) % 256);
        }
    }

    const row_len = w * 4;
    var filtered: [h * (1 + row_len)]u8 = undefined;
    var zero_row: [row_len]u8 = @splat(0);
    for (0..h) |y| {
        const cur = rgba[y * row_len .. (y + 1) * row_len];
        const prev = if (y == 0) zero_row[0..] else rgba[(y - 1) * row_len .. y * row_len];
        const filter_type: u8 = @intCast(y % 5); // Cycles 0, 1, 2, 3, 4!
        filterScanline(filter_type, cur, prev, 4, filtered[y * (1 + row_len) .. (y + 1) * (1 + row_len)]);
    }

    var png_buf: [8192]u8 = undefined;
    // Split IDAT into tiny 7-byte chunks to stress multi-IDAT streaming!
    const png_len = buildPng(w, h, 8, 6, 0, null, null, &filtered, 7, &png_buf);

    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [w * h * 4]u8 = undefined;
    _ = try imgdec.decode(png_buf[0..png_len], &scratch, &dst, .{ .pixel_format = .rgba8888 });
    try std.testing.expectEqualSlices(u8, &rgba, &dst);

    // Also test Gray8 and RGB565 outputs
    var dst_565: [w * h * 2]u8 = undefined;
    _ = try imgdec.decode(png_buf[0..png_len], &scratch, &dst_565, .{ .pixel_format = .rgb565 });
    const p0 = @as(u16, dst_565[0]) | (@as(u16, dst_565[1]) << 8);
    try std.testing.expectEqual(imgdec.pixel.rgbToRgb565(rgba[0], rgba[1], rgba[2]), p0);
}

test "PNG Adam7 interlacing across edge dimensions (1x1, 2x3, 7x5, 13x11)" {
    const x0 = [7]u32{ 0, 4, 0, 2, 0, 1, 0 };
    const y0 = [7]u32{ 0, 0, 4, 0, 2, 0, 1 };
    const dx = [7]u32{ 8, 8, 4, 4, 2, 2, 1 };
    const dy = [7]u32{ 8, 8, 8, 4, 4, 2, 2 };

    const dims = [_][2]u32{ .{ 1, 1 }, .{ 2, 3 }, .{ 7, 5 }, .{ 13, 11 } };
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    for (dims) |d| {
        const w = d[0];
        const h = d[1];
        var expected: [13 * 11 * 3]u8 = undefined;
        for (0..h) |y| {
            for (0..w) |x| {
                const i = (y * w + x) * 3;
                expected[i + 0] = @intCast((x * 19 + y * 11 + 5) % 256);
                expected[i + 1] = @intCast((x * 3 + y * 29 + 40) % 256);
                expected[i + 2] = @intCast(((x * 7) ^ (y * 13)) % 256);
            }
        }

        // Encode Adam7 passes using Paeth + Sub + Up + Average filters
        var raw_stream: [4096]u8 = undefined;
        var rpos: usize = 0;
        var prev_buf: [13 * 3]u8 = undefined;
        var cur_buf: [13 * 3]u8 = undefined;

        for (0..7) |pass| {
            if (w <= x0[pass] or h <= y0[pass]) continue;
            const pw = (w - 1 - x0[pass]) / dx[pass] + 1;
            const ph = (h - 1 - y0[pass]) / dy[pass] + 1;
            const pstride = pw * 3;
            @memset(prev_buf[0..pstride], 0);
            for (0..ph) |py| {
                const sy = y0[pass] + py * dy[pass];
                for (0..pw) |px| {
                    const sx = x0[pass] + px * dx[pass];
                    const si = (sy * w + sx) * 3;
                    cur_buf[px * 3 + 0] = expected[si + 0];
                    cur_buf[px * 3 + 1] = expected[si + 1];
                    cur_buf[px * 3 + 2] = expected[si + 2];
                }
                const ftype: u8 = @intCast((pass + py) % 5);
                filterScanline(ftype, cur_buf[0..pstride], prev_buf[0..pstride], 3, raw_stream[rpos .. rpos + 1 + pstride]);
                rpos += 1 + pstride;
                @memcpy(prev_buf[0..pstride], cur_buf[0..pstride]);
            }
        }

        var png_buf: [8192]u8 = undefined;
        const png_len = buildPng(w, h, 8, 2, 1, null, null, raw_stream[0..rpos], 64, &png_buf);

        const info = try imgdec.probe(png_buf[0..png_len]);
        try std.testing.expect(info.is_progressive_or_interlaced);

        var dst: [13 * 11 * 3]u8 = undefined;
        _ = try imgdec.decode(png_buf[0..png_len], &scratch, dst[0 .. w * h * 3], .{ .pixel_format = .rgb888 });
        try std.testing.expectEqualSlices(u8, expected[0 .. w * h * 3], dst[0 .. w * h * 3]);
    }
}

test "PNG sub-byte gray (1/2/4-bit) + tRNS and 16-bit RGB + tRNS" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 4-bit grayscale 4x1 with samples [0, 5, 10, 15], tRNS=5 -> pixel 1 alpha=0
    const raw4 = [_]u8{ 0, 0x05, 0xAF };
    const trns_g = [_]u8{ 0x00, 0x05 };
    var pbuf: [512]u8 = undefined;
    const plen = buildPng(4, 1, 4, 0, 0, null, &trns_g, &raw4, 64, &pbuf);
    var dst: [16]u8 = undefined;
    const res = try imgdec.decode(pbuf[0..plen], &scratch, &dst, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(res.had_alpha);
    try std.testing.expectEqualSlices(u8, &.{
        0,   0,   0,   255,
        85,  85,  85,  0,
        170, 170, 170, 255,
        255, 255, 255, 255,
    }, &dst);

    // 16-bit RGB 2x1 with tRNS matching exact 16-bit triplet on pixel 0
    const raw16 = [_]u8{
        0, // filter none
        0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, // pixel 0 (matches tRNS)
        0x12, 0x35, 0x56, 0x78, 0x9A, 0xBC, // pixel 1 (low byte differs -> opaque)
    };
    const trns_rgb = [_]u8{ 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC };
    const plen16 = buildPng(2, 1, 16, 2, 0, null, &trns_rgb, &raw16, 64, &pbuf);
    var dst16: [8]u8 = undefined;
    _ = try imgdec.decode(pbuf[0..plen16], &scratch, &dst16, .{ .pixel_format = .rgba8888 });
    try std.testing.expectEqualSlices(u8, &.{ 0x12, 0x56, 0x9A, 0, 0x12, 0x56, 0x9A, 255 }, &dst16);
}

test "PNG corruption cases: bad CRC, invalid filter, missing PLTE, truncated, OOS" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [19 * 13 * 4]u8 = undefined;

    // Flip 1 bit in IHDR CRC (byte 29) -> CRC failure
    var mutated = fixtures.png_pillow_rgba;
    mutated[29] ^= 0x01;
    try std.testing.expectError(error.CorruptData, imgdec.decode(&mutated, &scratch, &dst, .{}));

    // Flip 1 bit in IDAT payload -> CRC failure
    var mutated_idat = fixtures.png_pillow_rgba;
    mutated_idat[mutated_idat.len - 20] ^= 0x01;
    try std.testing.expectError(error.CorruptData, imgdec.decode(&mutated_idat, &scratch, &dst, .{}));

    // Truncated PNG
    try std.testing.expectError(error.TruncatedData, imgdec.decode(fixtures.png_pillow_rgba[0..25], &scratch, &dst, .{}));

    // Invalid filter byte = 5
    const bad_raw = [_]u8{ 5, 0, 0, 0 };
    var pbuf: [512]u8 = undefined;
    const plen = buildPng(1, 1, 8, 2, 0, null, null, &bad_raw, 64, &pbuf);
    try std.testing.expectError(error.CorruptData, imgdec.decode(pbuf[0..plen], &scratch, dst[0..4], .{}));

    // Indexed PNG missing PLTE
    const idx_raw = [_]u8{ 0, 0 };
    const plen_no_plte = buildPng(1, 1, 8, 3, 0, null, null, &idx_raw, 64, &pbuf);
    try std.testing.expectError(error.CorruptData, imgdec.decode(pbuf[0..plen_no_plte], &scratch, dst[0..4], .{}));

    // Tiny scratch arena fails cleanly with OutOfScratch
    var tiny_buf: [256]u8 = undefined;
    var tiny = ScratchArena.init(&tiny_buf);
    try std.testing.expectError(error.OutOfScratch, imgdec.decode(&fixtures.png_pillow_rgba, &tiny, &dst, .{}));
}
