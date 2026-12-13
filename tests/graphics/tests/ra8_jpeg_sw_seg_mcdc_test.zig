// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_jpeg_sw_seg_mcdc.c`.

const std = @import("std");
const c = @import("c");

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

const s_pad_jpeg = [_]u8{
    0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00,
    0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xD9,
};

const s_soi_eoi_jpeg = [_]u8{
    0xFF, 0xD8, 0xFF, 0xD9, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00,
    0x20, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const s_bad_seg_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x01 };
const s_over_seg_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0xFF };
const s_w0_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x10, 0x00, 0x00, 0x01, 0x01, 0x11, 0x00 };
const s_h0_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x00, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00 };
const s_sof2_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC2, 0x00, 0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00 };

const s_dht_then_sof0 = [_]u8{
    0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x02, 0xFF, 0xC0, 0x00, 0x0B,
    0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const s_dqt_then_sof0 = [_]u8{
    0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x03, 0x00, 0xFF, 0xC0, 0x00,
    0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const s_jpg_then_sof0 = [_]u8{
    0xFF, 0xD8, 0xFF, 0xC8, 0x00, 0x03, 0x00, 0xFF, 0xC0, 0x00,
    0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const s_lowmark_then_sof0 = [_]u8{
    0xFF, 0xD8, 0xFF, 0xBF, 0x00, 0x03, 0x00, 0xFF, 0xC0, 0x00,
    0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const s_dqt_short = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x01 };

const s_dqt_bad_pq = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x43, 0x10 } ++ @as([64]u8, @splat(0));
const s_dqt_bad_tq = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x43, 0x04 } ++ @as([64]u8, @splat(0));
const s_dht_bad_tc = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x14, 0x20 } ++ @as([16]u8, @splat(0));
const s_dht_bad_th = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x14, 0x02 } ++ @as([16]u8, @splat(0));

const s_app1_short = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x01 };
const s_app1_overrun = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF, 0x00, 0x00 };
const s_sof1_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC1, 0x00, 0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00 };
const s_dac_then_short = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC8, 0x00, 0x02, 0xFF, 0xD9 };
const s_rst0_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD0, 0xFF, 0xD9 };
const s_rst7_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD7, 0xFF, 0xD9 };
const s_dri_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDD, 0x00, 0x04, 0x00, 0x10, 0xFF, 0xD9 };
const s_eoi_only = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD9 };

test "jpeg_sw MC/DC get_dimensions: pad+marker+seg+wh decisions" {
    c.ra8_fake_mmap_reset();
    var w: u16 = 0;
    var h: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_jpeg_sw_get_dimensions(&s_pad_jpeg, s_pad_jpeg.len, &w, &h));
    try std.testing.expectEqual(@as(u16, 16), w);

    w = 0;
    h = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_jpeg_sw_get_dimensions(&s_soi_eoi_jpeg, s_soi_eoi_jpeg.len, &w, &h));
    try std.testing.expectEqual(@as(u16, 16), w);
    try std.testing.expectEqual(@as(u16, 32), h);

    try std.testing.expect(c.ra8_jpeg_sw_get_dimensions(&s_bad_seg_jpeg, s_bad_seg_jpeg.len, &w, &h) != c.k_ra8_ok);
    try std.testing.expect(c.ra8_jpeg_sw_get_dimensions(&s_over_seg_jpeg, s_over_seg_jpeg.len, &w, &h) != c.k_ra8_ok);
    try std.testing.expect(c.ra8_jpeg_sw_get_dimensions(&s_w0_jpeg, s_w0_jpeg.len, &w, &h) != c.k_ra8_ok);
    try std.testing.expect(c.ra8_jpeg_sw_get_dimensions(&s_h0_jpeg, s_h0_jpeg.len, &w, &h) != c.k_ra8_ok);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_jpeg_sw_get_dimensions(&s_sof2_jpeg, s_sof2_jpeg.len, &w, &h),
    );

    const ok_cases = [_][]const u8{
        &s_dht_then_sof0,
        &s_dqt_then_sof0,
        &s_jpg_then_sof0,
        &s_lowmark_then_sof0,
    };
    for (ok_cases) |case| {
        w = 0;
        h = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_jpeg_sw_get_dimensions(case.ptr, @intCast(case.len), &w, &h));
        try std.testing.expectEqual(@as(u16, 16), w);
        try std.testing.expectEqual(@as(u16, 16), h);
    }
}

test "jpeg_sw MC/DC decode: pad-skip + sof unsupported + RST marker" {
    c.ra8_fake_mmap_reset();
    var s_rgb_in: [k_jt_rgb_bytes]u8 = @splat(0);
    var s_rgb_out: [k_jt_rgb_bytes]u8 = @splat(0);
    var s_jpeg: [k_jt_jpeg_cap]u8 = @splat(0);
    internalFillGradient(&s_rgb_in, k_jt_w, k_jt_h);
    var produced: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_encode(&s_rgb_in, k_jt_w, k_jt_h, c.k_ra8_jpeg_sw_quality_high, &s_jpeg, k_jt_jpeg_cap, &produced),
    );
    var dw: u16 = 0;
    var dh: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_decode(&s_jpeg, produced, &s_rgb_out, k_jt_rgb_bytes, &dw, &dh),
    );

    const prog_jpeg = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC2, 0x00, 0x0B, 0x08, 0x00, 0x10,
        0x00, 0x10, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xD9,
    };
    var out_buf: [k_jpeg_out_small]u8 = @splat(0);
    var dw2: u16 = 0;
    var dh2: u16 = 0;
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&prog_jpeg, prog_jpeg.len, &out_buf, out_buf.len, &dw2, &dh2) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC dec_parse_dqt + dec_parse_dht guards" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_large]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;
    const cases = [_][]const u8{
        &s_dqt_short,
        &s_dqt_bad_pq,
        &s_dqt_bad_tq,
        &s_dht_bad_tc,
        &s_dht_bad_th,
    };
    for (cases) |case| {
        try std.testing.expect(
            c.ra8_jpeg_sw_decode(case.ptr, @intCast(case.len), &out, out.len, &dw, &dh) != c.k_ra8_ok,
        );
    }
}

test "jpeg_sw MC/DC dec_parse_sof0: ncomp + 4:4:4/4:2:0 disambig" {
    c.ra8_fake_mmap_reset();
    var s_rgb_in: [k_jt_rgb_bytes]u8 = @splat(0);
    var s_rgb_out: [k_jt_rgb_bytes]u8 = @splat(0);
    var s_jpeg: [k_jt_jpeg_cap]u8 = @splat(0);
    internalFillGradient(&s_rgb_in, k_jt_w, k_jt_h);

    var produced: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_encode(&s_rgb_in, k_jt_w, k_jt_h, c.k_ra8_jpeg_sw_quality_high, &s_jpeg, k_jt_jpeg_cap, &produced),
    );
    var dw: u16 = 0;
    var dh: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_decode(&s_jpeg, produced, &s_rgb_out, k_jt_rgb_bytes, &dw, &dh),
    );

    produced = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_encode(&s_rgb_in, k_jt_w, k_jt_h, c.k_ra8_jpeg_sw_quality_min, &s_jpeg, k_jt_jpeg_cap, &produced),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_jpeg_sw_decode(&s_jpeg, produced, &s_rgb_out, k_jt_rgb_bytes, &dw, &dh),
    );

    const sof0_ncomp2 = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0E, 0x08, 0x00, 0x10, 0x00,
        0x10, 0x02, 0x01, 0x11, 0x00, 0x02, 0x11, 0x00, 0xFF, 0xD9,
    };
    var out_buf: [k_jpeg_out_small]u8 = @splat(0);
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sof0_ncomp2, sof0_ncomp2.len, &out_buf, out_buf.len, &dw, &dh) != c.k_ra8_ok,
    );

    const sof0_bad_subsamp = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x21, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xD9,
    };
    try std.testing.expect(
        c.ra8_jpeg_sw_decode(&sof0_bad_subsamp, sof0_bad_subsamp.len, &out_buf, out_buf.len, &dw, &dh) != c.k_ra8_ok,
    );
}

test "jpeg_sw MC/DC dec_skip_segment + decode SOF-range" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_large]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    try std.testing.expect(c.ra8_jpeg_sw_decode(&s_app1_short, s_app1_short.len, &out, out.len, &dw, &dh) != c.k_ra8_ok);
    try std.testing.expect(c.ra8_jpeg_sw_decode(&s_app1_overrun, s_app1_overrun.len, &out, out.len, &dw, &dh) != c.k_ra8_ok);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_jpeg_sw_decode(&s_sof1_jpeg, s_sof1_jpeg.len, &out, out.len, &dw, &dh),
    );
    try std.testing.expect(c.ra8_jpeg_sw_decode(&s_dac_then_short, s_dac_then_short.len, &out, out.len, &dw, &dh) != c.k_ra8_ok);
}

test "jpeg_sw MC/DC decode: RST in marker chain" {
    c.ra8_fake_mmap_reset();
    var out: [k_jpeg_out_large]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    const cases = [_][]const u8{
        &s_rst0_jpeg,
        &s_rst7_jpeg,
        &s_dri_jpeg,
        &s_eoi_only,
    };
    for (cases) |case| {
        try std.testing.expect(
            c.ra8_jpeg_sw_decode(case.ptr, @intCast(case.len), &out, out.len, &dw, &dh) != c.k_ra8_ok,
        );
    }
}
