//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Geometry-probe vectors for `jof_probe_dims()`.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;

const k_p_hdr_cap: usize = 64;
const k_p_sniff_min: usize = 12;
const k_p_png_ihdr: usize = 24;
const k_p_w: u16 = 640;
const k_p_h: u16 = 400;
const k_p_over_dim: u32 = 40000;
const k_p_ihdr_w_ofs: usize = 16;
const k_p_ihdr_h_ofs: usize = 20;
const k_p_byte_mask: u32 = 0xFF;
const k_p_sh8: u5 = 8;
const k_p_sh16: u5 = 16;
const k_p_sh24: u5 = 24;
const k_p_filler: u8 = 0x5A;
const k_p_form_ofs: usize = 8;
const k_p_type_ofs: usize = 12;
const k_p_over_plat: u32 = 16385;
const k_p_len_lo_ofs: usize = 11;
const k_p_ihdr_len: u8 = 13;

fn internalWrBe32(buf: []u8, v: u32) void {
    buf[0] = @truncate((v >> k_p_sh24) & k_p_byte_mask);
    buf[1] = @truncate((v >> k_p_sh16) & k_p_byte_mask);
    buf[2] = @truncate((v >> k_p_sh8) & k_p_byte_mask);
    buf[3] = @truncate(v & k_p_byte_mask);
}

fn internalMakePng(buf: []u8, w: u32, h: u32) void {
    const png_sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    @memset(buf[0..k_p_png_ihdr], 0);
    @memcpy(buf[0..png_sig.len], &png_sig);
    buf[k_p_len_lo_ofs] = k_p_ihdr_len;
    @memcpy(buf[k_p_type_ofs..][0..4], "IHDR");
    internalWrBe32(buf[k_p_ihdr_w_ofs..][0..4], w);
    internalWrBe32(buf[k_p_ihdr_h_ofs..][0..4], h);
}

test "probe_dims: three null-pointer guards" {
    var hdr: [k_p_hdr_cap]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;
    internalMakePng(&hdr, k_p_w, k_p_h);
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_probe_dims(null, k_p_png_ihdr, &w, &h));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_probe_dims(&hdr, k_p_png_ihdr, null, &h));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_probe_dims(&hdr, k_p_png_ihdr, &w, null));
}

test "probe_dims: below the sniff window" {
    var hdr: [k_p_hdr_cap]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;
    internalMakePng(&hdr, k_p_w, k_p_h);
    try testing.expectEqual(jt.k_ra8_err_not_supported, ja.jof_probe_dims(&hdr, 0, &w, &h));
    try testing.expectEqual(jt.k_ra8_err_not_supported, ja.jof_probe_dims(&hdr, k_p_sniff_min - 1, &w, &h));
}

test "probe_dims: PNG IHDR arm and its truncation guard" {
    var hdr: [k_p_hdr_cap]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;
    internalMakePng(&hdr, k_p_w, k_p_h);
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_probe_dims(&hdr, k_p_png_ihdr, &w, &h));
    try testing.expectEqual(k_p_w, w);
    try testing.expectEqual(k_p_h, h);

    try testing.expectEqual(jt.k_ra8_err_not_supported, ja.jof_probe_dims(&hdr, k_p_png_ihdr - 1, &w, &h));

    internalMakePng(&hdr, k_p_w, k_p_h);
    @memcpy(hdr[k_p_type_ofs..][0..4], "sRGB");
    try testing.expectEqual(jt.k_ra8_err_not_supported, ja.jof_probe_dims(&hdr, k_p_png_ihdr, &w, &h));

    internalMakePng(&hdr, k_p_over_plat, k_p_h);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_probe_dims(&hdr, k_p_png_ihdr, &w, &h));
}

test "probe_dims: zero and over-cap geometry" {
    var hdr: [k_p_hdr_cap]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;
    internalMakePng(&hdr, 0, k_p_h);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_probe_dims(&hdr, k_p_png_ihdr, &w, &h));
    internalMakePng(&hdr, k_p_w, 0);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_probe_dims(&hdr, k_p_png_ihdr, &w, &h));
    internalMakePng(&hdr, k_p_over_dim, k_p_h);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_probe_dims(&hdr, k_p_png_ihdr, &w, &h));
    internalMakePng(&hdr, k_p_w, k_p_over_dim);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_probe_dims(&hdr, k_p_png_ihdr, &w, &h));
}

test "probe_dims: unknown magic and RIFF-but-not-WEBP" {
    var hdr: [k_p_hdr_cap]u8 = @splat(k_p_filler);
    var w: u16 = 0;
    var h: u16 = 0;
    try testing.expectEqual(jt.k_ra8_err_not_supported, ja.jof_probe_dims(&hdr, k_p_hdr_cap, &w, &h));

    @memset(&hdr, 0);
    @memcpy(hdr[0..4], "RIFF");
    @memcpy(hdr[k_p_form_ofs..][0..4], "AVI ");
    try testing.expectEqual(jt.k_ra8_err_not_supported, ja.jof_probe_dims(&hdr, k_p_hdr_cap, &w, &h));

    @memcpy(hdr[k_p_form_ofs..][0..4], "WEBP");
    try testing.expect(ja.jof_probe_dims(&hdr, k_p_hdr_cap, &w, &h) != jt.k_ra8_ok);
}

test "probe_dims: JPEG SOI dispatch arm" {
    var hdr: [k_p_hdr_cap]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;
    hdr[0] = 0xFF;
    hdr[1] = 0xD8;
    const rc = ja.jof_probe_dims(&hdr, k_p_hdr_cap, &w, &h);
    try testing.expect(rc != jt.k_ra8_err_not_supported);

    hdr[1] = 0x00;
    try testing.expectEqual(jt.k_ra8_err_not_supported, ja.jof_probe_dims(&hdr, k_p_hdr_cap, &w, &h));
}
