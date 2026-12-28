// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_jpeg_sw_decode_cov`.

const std = @import("std");
const c = @import("graphics_api");
const fixture = @import("ra8_jpeg_sw_decode_cov_fixture.zig");

var out: [fixture.cov_out_big]u8 = @splat(0);

fn covAppend(dst: []u8, off: *u32, seg: []const u8) !void {
    try std.testing.expect(@as(usize, off.*) + seg.len <= dst.len);
    @memcpy(dst[off.*..][0..seg.len], seg);
    off.* += @intCast(seg.len);
}

fn jdExpect(d: []const u8, want: c.Ra8Err) !void {
    var w: u16 = 0;
    var h: u16 = 0;
    try std.testing.expectEqual(
        want,
        c.fw_jpeg_sw_decode(d.ptr, @intCast(d.len), &out, fixture.cov_out_big, &w, &h),
    );
}

fn assertChromaFailure(sos: []const u8) !void {
    var buf: [fixture.jpeg_buf_large]u8 = @splat(0);
    const entropy = [_]u8{ 0x00, 0x00 };
    var w: u16 = 0;
    var h: u16 = 0;
    var n: u32 = 0;

    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_444);
    try covAppend(&buf, &n, &fixture.dht_dc);
    try covAppend(&buf, &n, &fixture.dht_ac);
    try covAppend(&buf, &n, sos);
    try covAppend(&buf, &n, &entropy);
    try covAppend(&buf, &n, &fixture.eoi);
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: len<4 / non-FF marker / skip-segment truncation" {
    c.ra8_fake_mmap_reset();
    const too_short = [_]u8{ 0xFF, 0xD8, 0xFF };
    var w: u16 = 0;
    var h: u16 = 0;
    var e = c.fw_jpeg_sw_decode(&too_short, too_short.len, &out, fixture.cov_out_big, &w, &h);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, e);

    const non_marker = [_]u8{ 0xFF, 0xD8, 0x00, 0x00, 0x00, 0x00 };
    e = c.fw_jpeg_sw_decode(&non_marker, non_marker.len, &out, fixture.cov_out_big, &w, &h);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, e);

    const skip_trunc = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE1 };
    e = c.fw_jpeg_sw_decode(&skip_trunc, skip_trunc.len, &out, fixture.cov_out_big, &w, &h);
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, e);
}

test "jpeg_dec_cov: dec_parse_dqt header + table-body guards" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;

    const dqt_hdr = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDB };
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&dqt_hdr, dqt_hdr.len, &out, fixture.cov_out_big, &w, &h),
    );

    const dqt_body = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x03, 0x00 };
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&dqt_body, dqt_body.len, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: dec_parse_dht header/BITS/total/VALS guards" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;

    const dht_hdr = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC4 };
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&dht_hdr, dht_hdr.len, &out, fixture.cov_out_big, &w, &h),
    );

    const dht_bits = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x03, 0x00 };
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&dht_bits, dht_bits.len, &out, fixture.cov_out_big, &w, &h),
    );

    const dht_total = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x13, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
        0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&dht_total, dht_total.len, &out, fixture.cov_out_big, &w, &h),
    );

    const dht_vals = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x13, 0x00, 0x0A, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&dht_vals, dht_vals.len, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: dec_parse_sof0 header/len/precision/comp guards" {
    c.ra8_fake_mmap_reset();
    const sof0_hdr = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0 };
    try jdExpect(&sof0_hdr, c.k_ra8_err_protocol_error);

    const sof0_len = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x05 };
    try jdExpect(&sof0_len, c.k_ra8_err_protocol_error);

    const sof0_prec = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x08,
        0x07, 0x00, 0x10, 0x00, 0x10, 0x01,
    };
    try jdExpect(&sof0_prec, c.k_ra8_err_not_supported);

    const sof0_comp = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x08,
        0x08, 0x00, 0x10, 0x00, 0x10, 0x01,
    };
    try jdExpect(&sof0_comp, c.k_ra8_err_protocol_error);
}

test "jpeg_dec_cov: dec_parse_sos header/len/ns guards" {
    c.ra8_fake_mmap_reset();
    var buf: [fixture.jpeg_buf_small]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;

    var n: u32 = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    const sos_marker = [_]u8{ 0xFF, 0xDA };
    try covAppend(&buf, &n, &sos_marker);
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );

    n = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    const sos_short = [_]u8{ 0xFF, 0xDA, 0x00, 0x05 };
    try covAppend(&buf, &n, &sos_short);
    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );

    n = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    const sos_ns2 = [_]u8{ 0xFF, 0xDA, 0x00, 0x06, 0x02, 0x01, 0x00, 0x00 };
    try covAppend(&buf, &n, &sos_ns2);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: dec_decode_scan output-size guard" {
    c.ra8_fake_mmap_reset();
    var buf: [fixture.jpeg_buf_small]u8 = @splat(0);
    var tiny: [fixture.cov_out_small]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;

    var n: u32 = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    try covAppend(&buf, &n, &fixture.sos_gray);
    const entropy = [_]u8{ 0x00, 0x00 };
    try covAppend(&buf, &n, &entropy);
    try covAppend(&buf, &n, &fixture.eoi);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.fw_jpeg_sw_decode(&buf, n, &tiny, fixture.cov_out_small, &w, &h),
    );
}

test "jpeg_dec_cov: dec_block DC failure -> y-block + scan propagation" {
    c.ra8_fake_mmap_reset();
    var buf: [fixture.jpeg_buf_small]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;

    var n: u32 = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    try covAppend(&buf, &n, &fixture.sos_gray);
    const entropy = [_]u8{ 0x00, 0x00 };
    try covAppend(&buf, &n, &entropy);
    try covAppend(&buf, &n, &fixture.eoi);

    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: dec_block DC magnitude underflow (r<0 && t!=0)" {
    c.ra8_fake_mmap_reset();
    var buf: [fixture.jpeg_buf_small]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;

    var n: u32 = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    try covAppend(&buf, &n, &fixture.dht_dc_t8);
    try covAppend(&buf, &n, &fixture.sos_gray);
    const entropy = [_]u8{0x00};
    try covAppend(&buf, &n, &entropy);
    try covAppend(&buf, &n, &fixture.eoi);

    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: dec_block AC Huffman failure (rs<0)" {
    c.ra8_fake_mmap_reset();
    var buf: [fixture.jpeg_buf_small]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;

    var n: u32 = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    try covAppend(&buf, &n, &fixture.dht_dc);
    try covAppend(&buf, &n, &fixture.sos_gray);
    const entropy = [_]u8{ 0x00, 0x00 };
    try covAppend(&buf, &n, &entropy);
    try covAppend(&buf, &n, &fixture.eoi);

    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: dec_block AC magnitude underflow (v<0)" {
    c.ra8_fake_mmap_reset();
    var buf: [fixture.jpeg_buf_large]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;

    var n: u32 = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    try covAppend(&buf, &n, &fixture.dht_dc);
    try covAppend(&buf, &n, &fixture.dht_ac_f0);
    try covAppend(&buf, &n, &fixture.sos_gray);
    const entropy = [_]u8{0x00};
    try covAppend(&buf, &n, &entropy);
    try covAppend(&buf, &n, &fixture.eoi);

    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: dec_block ZRL run + AC index overrun (k>=64)" {
    c.ra8_fake_mmap_reset();
    var buf: [fixture.jpeg_buf_mid]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;

    var n: u32 = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_8x8_gray);
    try covAppend(&buf, &n, &fixture.dht_dc);
    try covAppend(&buf, &n, &fixture.dht_ac_zrl);
    try covAppend(&buf, &n, &fixture.sos_gray);
    const entropy = [_]u8{0x08};
    try covAppend(&buf, &n, &entropy);
    try covAppend(&buf, &n, &fixture.eoi);

    try std.testing.expectEqual(
        c.k_ra8_err_protocol_error,
        c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h),
    );
}

test "jpeg_dec_cov: chroma Cb + Cr block failures + scan propagation" {
    c.ra8_fake_mmap_reset();
    try assertChromaFailure(&fixture.sos_444_cb_fail);
    try assertChromaFailure(&fixture.sos_444_cr_fail);
}

test "jpeg_dec_cov: 5x5 grayscale decode -- edge crop + gray emit" {
    c.ra8_fake_mmap_reset();
    var buf: [fixture.jpeg_buf_mid]u8 = @splat(0);
    var w: u16 = 0;
    var h: u16 = 0;

    var n: u32 = 0;
    try covAppend(&buf, &n, &fixture.soi);
    try covAppend(&buf, &n, &fixture.sof0_5x5_gray);
    try covAppend(&buf, &n, &fixture.dht_dc);
    try covAppend(&buf, &n, &fixture.dht_ac);
    try covAppend(&buf, &n, &fixture.sos_gray);
    const entropy = [_]u8{ 0x00, 0x00 };
    try covAppend(&buf, &n, &entropy);
    try covAppend(&buf, &n, &fixture.eoi);

    const e = c.fw_jpeg_sw_decode(&buf, n, &out, fixture.cov_out_big, &w, &h);
    try std.testing.expectEqual(c.k_ra8_ok, e);
    try std.testing.expectEqual(@as(u16, 5), w);
    try std.testing.expectEqual(@as(u16, 5), h);
}
