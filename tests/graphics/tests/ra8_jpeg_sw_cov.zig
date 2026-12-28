// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_jpeg_sw_cov`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_jpeg = @import("fw_jpeg");
const fw_err = fw_core.err;

const jpeg_huff_symbol: u8 = 0x42;

test "jpeg_sw_cov br_fill: empty buffer sets had_eoi" {
    var br: fw_jpeg.BitReader = .{};
    const r = fw_jpeg.brGetBits(&br, 8);
    try std.testing.expectEqual(@as(i32, -1), r);
    try std.testing.expectEqual(@as(u8, 1), br.had_eoi);
}

test "jpeg_sw_cov br_fill: 0xFF at end-of-stream sets had_eoi" {
    const buf = [_]u8{0xFF};
    var br: fw_jpeg.BitReader = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = fw_jpeg.brGetBits(&br, 1);
    try std.testing.expectEqual(@as(i32, -1), r);
    try std.testing.expectEqual(@as(u8, 1), br.had_eoi);
}

test "jpeg_sw_cov br_get_bits: refill branch succeeds (line 161)" {
    const buf = [_]u8{ 0x00, 0x00, 0x00, 0x00 };
    var br: fw_jpeg.BitReader = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = fw_jpeg.brGetBits(&br, 4);
    try std.testing.expectEqual(@as(i32, 0), r);
}

test "jpeg_sw_cov htab_decode: empty stream -> return -1 (line 264)" {
    const h: fw_jpeg.Htab = .{};
    var br: fw_jpeg.BitReader = .{};
    const r = fw_jpeg.htabDecode(&br, &h);
    try std.testing.expectEqual(@as(i32, -1), r);
}

test "jpeg_sw_cov htab_decode: j >= total -> return -1 (line 276)" {
    var h: fw_jpeg.Htab = .{};
    h.bits[0] = 1;
    h.vals[0] = jpeg_huff_symbol;
    fw_jpeg.htabBuild(&h);
    h.total = 0;

    const buf = [_]u8{0};
    var br: fw_jpeg.BitReader = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = fw_jpeg.htabDecode(&br, &h);
    try std.testing.expectEqual(@as(i32, -1), r);
}

test "jpeg_sw_cov htab_decode: loop stream underflow (line 282)" {
    var h: fw_jpeg.Htab = .{};
    fw_jpeg.htabBuild(&h);

    const buf = [_]u8{0x80};
    var br: fw_jpeg.BitReader = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = fw_jpeg.htabDecode(&br, &h);
    try std.testing.expectEqual(@as(i32, -1), r);
}

test "jpeg_sw_cov htab_decode: table miss after 16 iters (line 286)" {
    var h: fw_jpeg.Htab = .{};
    fw_jpeg.htabBuild(&h);

    const buf = [_]u8{ 0x00, 0x00, 0x00 };
    var br: fw_jpeg.BitReader = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = fw_jpeg.htabDecode(&br, &h);
    try std.testing.expectEqual(@as(i32, -1), r);
}

test "jpeg_sw_cov get_dimensions: jpeg_len<4 -> invalid_size (line 495)" {
    const buf = [_]u8{ 0xFF, 0xD8, 0xFF };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = fw_jpeg.getDimensionsCode(&buf, 3, &w, &h);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), e);
}

test "jpeg_sw_cov get_dimensions: non-FF byte -> protocol_error (line 503)" {
    const buf = [_]u8{ 0xFF, 0xD8, 0x00, 0x00, 0x00, 0x00 };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = fw_jpeg.getDimensionsCode(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.protocol_error), e);
}

test "jpeg_sw_cov get_dimensions: pad run to EOF (line 511)" {
    const buf = [_]u8{ 0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = fw_jpeg.getDimensionsCode(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.protocol_error), e);
}

test "jpeg_sw_cov get_dimensions: truncated after marker (line 520)" {
    const buf = [_]u8{ 0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xC0 };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = fw_jpeg.getDimensionsCode(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.protocol_error), e);
}

test "jpeg_sw_cov get_dimensions: SOF0 seglen<8 -> protocol_error (line 528)" {
    const buf = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x05, 0xAA, 0xBB, 0xCC };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = fw_jpeg.getDimensionsCode(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.protocol_error), e);
}

test "jpeg_sw_cov get_dimensions: SOF0 precision!=8 -> not_supported (line 532)" {
    const buf = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x0C, 0x00,
        0x10, 0x00,
        0x10, 0x01,
        0x01, 0x11,
        0x00,
    };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = fw_jpeg.getDimensionsCode(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), e);
}
