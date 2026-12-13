// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_jpeg_sw_hdr_mcdc.c`.

const std = @import("std");
const c = @import("c");

const k_jpeg_marker_soi: u8 = 0xD8;
const k_jpeg_out_small: usize = 64;
const k_byte_mask: u32 = 0xFF;
const k_jpeg_out_large: usize = 256;

const k_jt_w: u16 = 16;
const k_jt_h: u16 = 16;
const k_jt_rgb_bytes: usize = 16 * 16 * 3;
const k_jt_jpeg_cap: usize = 4096;

fn internalFillGradient(rgb: []u8, w: u16, h: u16) void {
    for (0..h) |y| {
        for (0..w) |x| {
            const i = (y * w + x) * 3;
            rgb[i + 0] = @intCast((x * 16) & k_byte_mask);
            rgb[i + 1] = @intCast((y * 16) & k_byte_mask);
            rgb[i + 2] = @intCast(((x + y) * 8) & k_byte_mask);
        }
    }
}

test "jpeg_sw MC/DC decode/get_dimensions: pad-byte while-loop" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_large]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    const many_pad = [_]u8{ 0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xFF, 0xD9 };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&many_pad, many_pad.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );
    try std.testing.expect(
        c.ra8_jpeg_sw_get_dimensions(&many_pad, many_pad.len, &dw, &dh) != c.k_ra8_ok,
    );

    const pad_eob = [_]u8{ 0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xFF };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&pad_eob, pad_eob.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC get_dimensions: seglen<2 vs seglen>buf" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;

    const short_seg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x01 };
    try std.testing.expect(
        c.ra8_jpeg_sw_get_dimensions(&short_seg, short_seg.len, &w, &h) != c.k_ra8_ok,
    );

    const over_seg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xFF, 0x00, 0x00 };
    try std.testing.expect(
        c.ra8_jpeg_sw_get_dimensions(&over_seg, over_seg.len, &w, &h) != c.k_ra8_ok,
    );

    const app0_then_sof0 = [_]u8{
        0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, 0xFF, 0xC0, 0x00,
        0x0B, 0x08, 0x00, 0x20, 0x00, 0x40, 0x01, 0x01, 0x11, 0x00,
    };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_get_dimensions(&app0_then_sof0, app0_then_sof0.len, &w, &h),
    );
    try std.testing.expectEqual(@as(u16, 64), w);
    try std.testing.expectEqual(@as(u16, 32), h);
}

test "jpeg_sw MC/DC decode: SOS arrives before SOF0" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_large]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;
    const sos_first = [_]u8{
        0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x08,
        0x01, 0x01, 0x00, 0x00, 0x3F, 0x00,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sos_first, sos_first.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC dec_parse_dht: tc/th independence pairs" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_small]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    const dht_ff = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x13, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    };
    _ = c.ra8_jpeg_sw_decode(&dht_ff, dht_ff.len, &out, out.len, &dw, &dh);

    const dht_tf = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x13, 0x20, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&dht_tf, dht_tf.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );

    const dht_ft = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x13, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&dht_ft, dht_ft.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC dec_parse_sof0: ncomp=1 pair" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_small]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;
    const sof0_ncomp1 = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x10,
        0x00, 0x10, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xD9,
    };
    _ = c.ra8_jpeg_sw_decode(&sof0_ncomp1, sof0_ncomp1.len, &out, out.len, &dw, &dh);
}

test "jpeg_sw MC/DC dec_parse_sof0: 4:4:4 chroma" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_small]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    const sof0_444 = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x11, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xD9,
    };
    _ = c.ra8_jpeg_sw_decode(&sof0_444, sof0_444.len, &out, out.len, &dw, &dh);

    const sof0_h1v2 = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x12, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xD9,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sof0_h1v2, sof0_h1v2.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC dec_parse_sof0: is_420 6-cond independence" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_small]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    const sof0_c1f = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x11, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xD9,
    };
    _ = c.ra8_jpeg_sw_decode(&sof0_c1f, sof0_c1f.len, &out, out.len, &dw, &dh);

    const sof0_c3f = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x22, 0x00, 0x02, 0x21, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xD9,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sof0_c3f, sof0_c3f.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );

    const sof0_c4f = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x22, 0x00, 0x02, 0x12, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xD9,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sof0_c4f, sof0_c4f.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );

    const sof0_c5f = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x21, 0x01, 0xFF, 0xD9,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sof0_c5f, sof0_c5f.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );

    const sof0_c6f = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x22, 0x00, 0x02, 0x11, 0x01, 0x03, 0x12, 0x01, 0xFF, 0xD9,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sof0_c6f, sof0_c6f.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC dec_parse_sos: dc_id/ac_id independence pairs" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_small]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    const sos_tf = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x10, 0x00,
        0x10, 0x01,
        0x01, 0x11,
        0x00, 0xFF,
        0xDA, 0x00,
        0x08, 0x01,
        0x01, 0x20,
        0x00, 0x3F,
        0x00, 0xFF,
        0xD9,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sos_tf, sos_tf.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );

    const sos_ft = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x10,
        0x00, 0x10, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xDA, 0x00,
        0x08, 0x01, 0x01, 0x02, 0x00, 0x3F, 0x00, 0xFF, 0xD9,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sos_ft, sos_ft.len, &out, out.len, &dw, &dh) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC get_dimensions: pad-run extends to EOF" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;
    const pad_to_eof = [_]u8{ 0xFF, 0xD8, 0xFF, 0xFF, 0xFF };
    try std.testing.expect(
        c.ra8_jpeg_sw_get_dimensions(&pad_to_eof, pad_to_eof.len, &w, &h) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC get_dimensions: SOI mid-walk continue" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;
    const soi_mid = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xD8,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x10, 0x00,
        0x10, 0x01,
        0x01, 0x11,
        0x00,
    };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_get_dimensions(&soi_mid, soi_mid.len, &w, &h),
    );
    try std.testing.expectEqual(@as(u16, 16), w);
    try std.testing.expectEqual(@as(u16, 16), h);
}

test "jpeg_sw MC/DC get_dimensions: skip APP0 + JPG marker" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;

    const app0_then_sof0 = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xE0,
        0x00, 0x04,
        0x00, 0x00,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x10, 0x00,
        0x10, 0x01,
        0x01, 0x11,
        0x00,
    };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_get_dimensions(&app0_then_sof0, app0_then_sof0.len, &w, &h),
    );
    try std.testing.expectEqual(@as(u16, 16), w);

    const jpg_then_sof0 = [_]u8{
        0xFF, 0xD8,
        0xFF, 0xC8,
        0x00, 0x04,
        0x00, 0x00,
        0xFF, 0xC0,
        0x00, 0x0B,
        0x08, 0x00,
        0x10, 0x00,
        0x10, 0x01,
        0x01, 0x11,
        0x00,
    };
    w = 0;
    h = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_get_dimensions(&jpg_then_sof0, jpg_then_sof0.len, &w, &h),
    );
    try std.testing.expectEqual(@as(u16, 16), w);
}

test "jpeg_sw MC/DC decode: skip APPn marker mid-stream" {
    c.ra8_fake_mmap_reset();
    var s_rgb_in: [k_jt_rgb_bytes]u8 = @splat(0);
    var s_rgb_out: [k_jt_rgb_bytes]u8 = @splat(0);
    var s_jpeg: [k_jt_jpeg_cap]u8 = @splat(0);
    internalFillGradient(&s_rgb_in, k_jt_w, k_jt_h);

    var produced: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_encode(
            &s_rgb_in,
            k_jt_w,
            k_jt_h,
            c.k_ra8_jpeg_sw_quality_high,
            &s_jpeg,
            k_jt_jpeg_cap,
            &produced,
        ),
    );

    var s_spliced: [k_jt_jpeg_cap + 16]u8 = @splat(0);
    const app0_payload = [_]u8{ 0xFF, 0xE0, 0x00, 0x06, 0x4A, 0x46, 0x49, 0x46 };
    s_spliced[0] = k_byte_mask;
    s_spliced[1] = k_jpeg_marker_soi;
    @memcpy(s_spliced[2..][0..app0_payload.len], &app0_payload);
    @memcpy(s_spliced[2 + app0_payload.len ..][0 .. produced - 2], s_jpeg[2..produced]);
    const spliced_len: u32 = produced + @as(u32, app0_payload.len);

    var dw: u16 = 0;
    var dh: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_decode(&s_spliced, spliced_len, &s_rgb_out, k_jt_rgb_bytes, &dw, &dh),
    );
    try std.testing.expectEqual(k_jt_w, dw);
}
