// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_jpeg_sw_cov.c`.

const std = @import("std");
const c = @import("graphics_test_compat");

const k_jpeg_huff_symbol: u8 = 0x42;

test "jpeg_sw_cov br_fill: empty buffer sets had_eoi" {
    c.ra8_fake_mmap_reset();
    var br: c.fw_jpeg_bitreader_t = .{};
    const r = c.priv_jpeg_sw_br_get_bits(&br, 8);
    try std.testing.expectEqual(@as(i32, -1), r);
    try std.testing.expectEqual(@as(u8, 1), br.had_eoi);
}

test "jpeg_sw_cov br_fill: 0xFF at end-of-stream sets had_eoi" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{0xFF};
    var br: c.fw_jpeg_bitreader_t = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = c.priv_jpeg_sw_br_get_bits(&br, 1);
    try std.testing.expectEqual(@as(i32, -1), r);
    try std.testing.expectEqual(@as(u8, 1), br.had_eoi);
}

test "jpeg_sw_cov br_get_bits: refill branch succeeds (line 161)" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{ 0x00, 0x00, 0x00, 0x00 };
    var br: c.fw_jpeg_bitreader_t = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = c.priv_jpeg_sw_br_get_bits(&br, 4);
    try std.testing.expectEqual(@as(i32, 0), r);
}

test "jpeg_sw_cov htab_decode: empty stream -> return -1 (line 264)" {
    c.ra8_fake_mmap_reset();
    const h: c.fw_jpeg_htab_t = .{};
    var br: c.fw_jpeg_bitreader_t = .{};
    const r = c.priv_jpeg_sw_htab_decode(&br, &h);
    try std.testing.expectEqual(@as(i32, -1), r);
}

test "jpeg_sw_cov htab_decode: j >= total -> return -1 (line 276)" {
    c.ra8_fake_mmap_reset();
    var h: c.fw_jpeg_htab_t = .{};
    h.bits[0] = 1;
    h.vals[0] = k_jpeg_huff_symbol;
    c.priv_jpeg_sw_htab_build(&h);
    h.total = 0;

    const buf = [_]u8{0};
    var br: c.fw_jpeg_bitreader_t = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = c.priv_jpeg_sw_htab_decode(&br, &h);
    try std.testing.expectEqual(@as(i32, -1), r);
}

test "jpeg_sw_cov htab_decode: loop stream underflow (line 282)" {
    c.ra8_fake_mmap_reset();
    var h: c.fw_jpeg_htab_t = .{};
    c.priv_jpeg_sw_htab_build(&h);

    const buf = [_]u8{0x80};
    var br: c.fw_jpeg_bitreader_t = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = c.priv_jpeg_sw_htab_decode(&br, &h);
    try std.testing.expectEqual(@as(i32, -1), r);
}

test "jpeg_sw_cov htab_decode: table miss after 16 iters (line 286)" {
    c.ra8_fake_mmap_reset();
    var h: c.fw_jpeg_htab_t = .{};
    c.priv_jpeg_sw_htab_build(&h);

    const buf = [_]u8{ 0x00, 0x00, 0x00 };
    var br: c.fw_jpeg_bitreader_t = .{
        .buf = &buf,
        .len = buf.len,
    };
    const r = c.priv_jpeg_sw_htab_decode(&br, &h);
    try std.testing.expectEqual(@as(i32, -1), r);
}

test "jpeg_sw_cov get_dimensions: jpeg_len<4 -> invalid_size (line 495)" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{ 0xFF, 0xD8, 0xFF };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = c.fw_jpeg_sw_get_dimensions(&buf, 3, &w, &h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), e);
}

test "jpeg_sw_cov get_dimensions: non-FF byte -> protocol_error (line 503)" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{ 0xFF, 0xD8, 0x00, 0x00, 0x00, 0x00 };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = c.fw_jpeg_sw_get_dimensions(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_protocol_error), e);
}

test "jpeg_sw_cov get_dimensions: pad run to EOF (line 511)" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{ 0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = c.fw_jpeg_sw_get_dimensions(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_protocol_error), e);
}

test "jpeg_sw_cov get_dimensions: truncated after marker (line 520)" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{ 0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xC0 };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = c.fw_jpeg_sw_get_dimensions(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_protocol_error), e);
}

test "jpeg_sw_cov get_dimensions: SOF0 seglen<8 -> protocol_error (line 528)" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x05, 0xAA, 0xBB, 0xCC };
    var w: u16 = 0;
    var h: u16 = 0;
    const e = c.fw_jpeg_sw_get_dimensions(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_protocol_error), e);
}

test "jpeg_sw_cov get_dimensions: SOF0 precision!=8 -> not_supported (line 532)" {
    c.ra8_fake_mmap_reset();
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
    const e = c.fw_jpeg_sw_get_dimensions(&buf, buf.len, &w, &h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), e);
}
