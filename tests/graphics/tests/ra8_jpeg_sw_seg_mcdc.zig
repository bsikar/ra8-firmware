// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_jpeg_sw_seg_mcdc`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_jpeg = @import("fw_jpeg");
const fw_err = fw_core.err;
const jpeg_quality_min: u8 = 1;
const jpeg_quality_high: u8 = 90;

const jpeg_out_small: usize = 64;
const byte_mask: u32 = 0xFF;
const jpeg_out_large: usize = 256;

const jt_w: u16 = 16;
const jt_h: u16 = 16;
const jt_rgb_bytes: usize = 16 * 16 * 3;
const jt_jpeg_cap: usize = 4096;

fn fillGradient(rgb: []u8, w: u16, h: u16) void {
    for (0..h) |y| {
        for (0..w) |x| {
            const i = (y * w + x) * 3;
            rgb[i + 0] = @intCast((x * 16) & byte_mask);
            rgb[i + 1] = @intCast((y * 16) & byte_mask);
            rgb[i + 2] = @intCast(((x + y) * 8) & byte_mask);
        }
    }
}

const pad_jpeg = [_]u8{
    0xFF, 0xD8, 0xFF, 0xFF, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00,
    0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xD9,
};

const soi_eoi_jpeg = [_]u8{
    0xFF, 0xD8, 0xFF, 0xD9, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00,
    0x20, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const bad_seg_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x01 };
const over_seg_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0xFF };
const w0_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x10, 0x00, 0x00, 0x01, 0x01, 0x11, 0x00 };
const h0_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x00, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00 };
const sof2_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC2, 0x00, 0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00 };

const dht_then_sof0 = [_]u8{
    0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x02, 0xFF, 0xC0, 0x00, 0x0B,
    0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const dqt_then_sof0 = [_]u8{
    0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x03, 0x00, 0xFF, 0xC0, 0x00,
    0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const jpg_then_sof0 = [_]u8{
    0xFF, 0xD8, 0xFF, 0xC8, 0x00, 0x03, 0x00, 0xFF, 0xC0, 0x00,
    0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const lowmark_then_sof0 = [_]u8{
    0xFF, 0xD8, 0xFF, 0xBF, 0x00, 0x03, 0x00, 0xFF, 0xC0, 0x00,
    0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00,
};

const dqt_short = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x01 };

const dqt_bad_pq = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x43, 0x10 } ++ @as([64]u8, @splat(0));
const dqt_bad_tq = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x43, 0x04 } ++ @as([64]u8, @splat(0));
const dht_bad_tc = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x14, 0x20 } ++ @as([16]u8, @splat(0));
const dht_bad_th = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC4, 0x00, 0x14, 0x02 } ++ @as([16]u8, @splat(0));

const app1_short = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x01 };
const app1_overrun = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF, 0x00, 0x00 };
const sof1_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC1, 0x00, 0x0B, 0x08, 0x00, 0x10, 0x00, 0x10, 0x01, 0x01, 0x11, 0x00 };
const dac_then_short = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC8, 0x00, 0x02, 0xFF, 0xD9 };
const rst0_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD0, 0xFF, 0xD9 };
const rst7_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD7, 0xFF, 0xD9 };
const dri_jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDD, 0x00, 0x04, 0x00, 0x10, 0xFF, 0xD9 };
const eoi_only = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD9 };

test "jpeg_sw MC/DC get_dimensions: pad+marker+seg+wh decisions" {
    var w: u16 = 0;
    var h: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, fw_jpeg.getDimensionsCode(&pad_jpeg, pad_jpeg.len, &w, &h));
    try std.testing.expectEqual(@as(u16, 16), w);

    w = 0;
    h = 0;
    try std.testing.expectEqual(fw_err.ok, fw_jpeg.getDimensionsCode(&soi_eoi_jpeg, soi_eoi_jpeg.len, &w, &h));
    try std.testing.expectEqual(@as(u16, 16), w);
    try std.testing.expectEqual(@as(u16, 32), h);

    try std.testing.expect(fw_jpeg.getDimensionsCode(&bad_seg_jpeg, bad_seg_jpeg.len, &w, &h) != fw_err.ok);
    try std.testing.expect(fw_jpeg.getDimensionsCode(&over_seg_jpeg, over_seg_jpeg.len, &w, &h) != fw_err.ok);
    try std.testing.expect(fw_jpeg.getDimensionsCode(&w0_jpeg, w0_jpeg.len, &w, &h) != fw_err.ok);
    try std.testing.expect(fw_jpeg.getDimensionsCode(&h0_jpeg, h0_jpeg.len, &w, &h) != fw_err.ok);
    try std.testing.expectEqual(
        fw_err.not_supported,
        fw_jpeg.getDimensionsCode(&sof2_jpeg, sof2_jpeg.len, &w, &h),
    );

    const ok_cases = [_][]const u8{
        &dht_then_sof0,
        &dqt_then_sof0,
        &jpg_then_sof0,
        &lowmark_then_sof0,
    };
    for (ok_cases) |case| {
        w = 0;
        h = 0;
        try std.testing.expectEqual(fw_err.ok, fw_jpeg.getDimensionsCode(case.ptr, @intCast(case.len), &w, &h));
        try std.testing.expectEqual(@as(u16, 16), w);
        try std.testing.expectEqual(@as(u16, 16), h);
    }
}

test "jpeg_sw MC/DC decode: pad-skip + sof unsupported + RST marker" {
    var rgb_in: [jt_rgb_bytes]u8 = @splat(0);
    var rgb_out: [jt_rgb_bytes]u8 = @splat(0);
    var jpeg: [jt_jpeg_cap]u8 = @splat(0);
    fillGradient(&rgb_in, jt_w, jt_h);
    var produced: u32 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.encodeCode(&rgb_in, jt_w, jt_h, jpeg_quality_high, &jpeg, jt_jpeg_cap, &produced),
    );
    var dw: u16 = 0;
    var dh: u16 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.decodeCode(&jpeg, produced, &rgb_out, jt_rgb_bytes, &dw, &dh),
    );

    const prog_jpeg = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC2, 0x00, 0x0B, 0x08, 0x00, 0x10,
        0x00, 0x10, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xD9,
    };
    var out_buf: [jpeg_out_small]u8 = @splat(0);
    var dw2: u16 = 0;
    var dh2: u16 = 0;
    try std.testing.expect(
        fw_jpeg.decodeCode(&prog_jpeg, prog_jpeg.len, &out_buf, out_buf.len, &dw2, &dh2) != fw_err.ok,
    );
}

test "jpeg_sw MC/DC dec_parse_dqt + dec_parse_dht guards" {
    var out: [jpeg_out_large]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;
    const cases = [_][]const u8{
        &dqt_short,
        &dqt_bad_pq,
        &dqt_bad_tq,
        &dht_bad_tc,
        &dht_bad_th,
    };
    for (cases) |case| {
        try std.testing.expect(
            fw_jpeg.decodeCode(case.ptr, @intCast(case.len), &out, out.len, &dw, &dh) != fw_err.ok,
        );
    }
}

test "jpeg_sw MC/DC dec_parse_sof0: ncomp + 4:4:4/4:2:0 disambig" {
    var rgb_in: [jt_rgb_bytes]u8 = @splat(0);
    var rgb_out: [jt_rgb_bytes]u8 = @splat(0);
    var jpeg: [jt_jpeg_cap]u8 = @splat(0);
    fillGradient(&rgb_in, jt_w, jt_h);

    var produced: u32 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.encodeCode(&rgb_in, jt_w, jt_h, jpeg_quality_high, &jpeg, jt_jpeg_cap, &produced),
    );
    var dw: u16 = 0;
    var dh: u16 = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.decodeCode(&jpeg, produced, &rgb_out, jt_rgb_bytes, &dw, &dh),
    );

    produced = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.encodeCode(&rgb_in, jt_w, jt_h, jpeg_quality_min, &jpeg, jt_jpeg_cap, &produced),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        fw_jpeg.decodeCode(&jpeg, produced, &rgb_out, jt_rgb_bytes, &dw, &dh),
    );

    const sof0_ncomp2 = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x0E, 0x08, 0x00, 0x10, 0x00,
        0x10, 0x02, 0x01, 0x11, 0x00, 0x02, 0x11, 0x00, 0xFF, 0xD9,
    };
    var out_buf: [jpeg_out_small]u8 = @splat(0);
    try std.testing.expect(
        fw_jpeg.decodeCode(&sof0_ncomp2, sof0_ncomp2.len, &out_buf, out_buf.len, &dw, &dh) != fw_err.ok,
    );

    const sof0_bad_subsamp = [_]u8{
        0xFF, 0xD8, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x10, 0x00, 0x10, 0x03,
        0x01, 0x21, 0x00, 0x02, 0x11, 0x01, 0x03, 0x11, 0x01, 0xFF, 0xD9,
    };
    try std.testing.expect(
        fw_jpeg.decodeCode(&sof0_bad_subsamp, sof0_bad_subsamp.len, &out_buf, out_buf.len, &dw, &dh) != fw_err.ok,
    );
}

test "jpeg_sw MC/DC dec_skip_segment + decode SOF-range" {
    var out: [jpeg_out_large]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    try std.testing.expect(fw_jpeg.decodeCode(&app1_short, app1_short.len, &out, out.len, &dw, &dh) != fw_err.ok);
    try std.testing.expect(fw_jpeg.decodeCode(&app1_overrun, app1_overrun.len, &out, out.len, &dw, &dh) != fw_err.ok);
    try std.testing.expectEqual(
        fw_err.not_supported,
        fw_jpeg.decodeCode(&sof1_jpeg, sof1_jpeg.len, &out, out.len, &dw, &dh),
    );
    try std.testing.expect(fw_jpeg.decodeCode(&dac_then_short, dac_then_short.len, &out, out.len, &dw, &dh) != fw_err.ok);
}

test "jpeg_sw MC/DC decode: RST in marker chain" {
    var out: [jpeg_out_large]u8 = @splat(0);
    var dw: u16 = 0;
    var dh: u16 = 0;

    const cases = [_][]const u8{
        &rst0_jpeg,
        &rst7_jpeg,
        &dri_jpeg,
        &eoi_only,
    };
    for (cases) |case| {
        try std.testing.expect(
            fw_jpeg.decodeCode(case.ptr, @intCast(case.len), &out, out.len, &dw, &dh) != fw_err.ok,
        );
    }
}
