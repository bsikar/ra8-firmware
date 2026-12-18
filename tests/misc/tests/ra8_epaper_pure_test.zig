// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_epaper_pure.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");
const hal = @import("ra8_hal");

const k_test_panel_w: u16 = 800;
const k_test_panel_h: u16 = 600;
const k_test_devinfo_words: usize = 20;
const k_test_buf_lo: u16 = 0x1234;
const k_test_buf_hi: u16 = 0x0012;
const k_test_buf_base: u32 = 0x00121234;
const k_test_lut_w0: u16 = 0x4D36;
const k_test_lut_w1: u16 = 0x3431;
const k_test_ctrl_word: u16 = 0x0107;
const k_test_a2_m641: u8 = 4;
const k_test_panel_64: u16 = 64;
const k_test_panel_40: u16 = 40;
const k_test_panel_32: u16 = 32;
const k_test_lut_word0: usize = 12;
const k_test_lut_word1: usize = 13;
const k_test_offgrid_w: u16 = 40;

fn pureBusXfer8(ctx: ?*anyopaque, tx: u8, rx: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = tx;
    if (rx != null) {
        rx.* = 0;
    }
    return c.k_ra8_ok;
}

fn makeCfg() hal.epaper.Cfg {
    return .{
        .bus = .{ .xfer8 = pureBusXfer8, .ctx = null },
        .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
        .reset_pin = 0,
        .busy_pin = 0,
        .panel_width = k_test_panel_w,
        .panel_height = k_test_panel_h,
    };
}

test "epaper: GET_DEV_INFO decode layout + guards" {
    var words: [k_test_devinfo_words]u16 = @splat(0);
    words[0] = k_test_panel_w;
    words[1] = k_test_panel_h;
    words[2] = k_test_buf_lo;
    words[3] = k_test_buf_hi;
    words[k_test_lut_word0] = k_test_lut_w0;
    words[k_test_lut_word1] = k_test_lut_w1;
    words[4] = k_test_ctrl_word;

    var info = std.mem.zeroes(hal.epaper.DevInfo);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_decode_dev_info(null, k_test_devinfo_words, &info));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_decode_dev_info(&words, k_test_devinfo_words, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_decode_dev_info(&words, k_test_devinfo_words - 1, &info));

    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_decode_dev_info(&words, k_test_devinfo_words, &info));
    try std.testing.expectEqual(k_test_panel_w, info.panel_width);
    try std.testing.expectEqual(k_test_panel_h, info.panel_height);
    try std.testing.expectEqual(k_test_buf_base, info.image_buf_base);
    try std.testing.expectEqualStrings("M641", std.mem.sliceTo(&info.lut_version, 0));
    try std.testing.expectEqualStrings("", std.mem.sliceTo(&info.fw_version, 0));

    var wf = std.mem.zeroes(hal.epaper.Waveform);
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_waveform_cfg_for_lut(@ptrCast(&info.lut_version), &wf));
    try std.testing.expectEqual(k_test_a2_m641, wf.a2);
}

test "epaper MC/DC: waveform validation 3-cond + 4-cond, image_bytes 2-cond" {
    var cfg = makeCfg();

    // Decision A
    cfg.waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_validate_cfg(&cfg));
    cfg.waveform = .{ .init = 0, .du = 0, .gc16 = 2, .a2 = 4 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_validate_cfg(&cfg));
    cfg.waveform = .{ .init = 0, .du = 1, .gc16 = 0, .a2 = 4 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_validate_cfg(&cfg));
    cfg.waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_validate_cfg(&cfg));

    // Decision B
    const over: u8 = @as(u8, hal.epaper.wf_mode_max) + 1;
    cfg.waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_validate_cfg(&cfg));
    cfg.waveform = .{ .init = over, .du = 1, .gc16 = 2, .a2 = 4 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_validate_cfg(&cfg));
    cfg.waveform = .{ .init = 0, .du = over, .gc16 = 2, .a2 = 4 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_validate_cfg(&cfg));
    cfg.waveform = .{ .init = 0, .du = 1, .gc16 = over, .a2 = 4 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_validate_cfg(&cfg));
    cfg.waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = over };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_validate_cfg(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.epaper.ra8_epaper_validate_cfg(null));

    // Decision C
    var bytes: usize = 0;
    const ok: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 8 };
    const no_w: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 0, .height = 8 };
    const no_h: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 8, .height = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_image_bytes(&ok, hal.epaper.pf_8bpp, &bytes));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, hal.epaper.ra8_epaper_image_bytes(&no_w, hal.epaper.pf_8bpp, &bytes));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, hal.epaper.ra8_epaper_image_bytes(&no_h, hal.epaper.pf_8bpp, &bytes));
}

test "epaper MC/DC: align_area clamp 2-condition" {
    var v1: hal.epaper.Area = .{ .x = 0, .y = 0, .width = 32, .height = 1 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_align_area(&v1, hal.epaper.pf_1bpp, k_test_panel_64));
    try std.testing.expectEqual(@as(u16, 0), v1.x);
    try std.testing.expectEqual(@as(u16, 32), v1.width);

    var v2: hal.epaper.Area = .{ .x = 32, .y = 0, .width = 0, .height = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_align_area(&v2, hal.epaper.pf_1bpp, k_test_panel_32));

    var v3: hal.epaper.Area = .{ .x = 0, .y = 0, .width = k_test_offgrid_w, .height = 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.epaper.ra8_epaper_align_area(&v3, hal.epaper.pf_1bpp, k_test_panel_40));
}

test "epaper MC/DC: init geometry cross-check 2-condition" {
    var cfg = makeCfg();
    cfg.panel_width = k_test_panel_w;
    cfg.panel_height = k_test_panel_h;

    var info = std.mem.zeroes(hal.epaper.DevInfo);
    info.panel_width = k_test_panel_w;
    info.panel_height = k_test_panel_h;
    try std.testing.expect(hal.epaper.ra8_epaper_geometry_agrees(&info, &cfg));

    info.panel_width = k_test_panel_w + 1;
    info.panel_height = k_test_panel_h;
    try std.testing.expect(!hal.epaper.ra8_epaper_geometry_agrees(&info, &cfg));

    info.panel_width = k_test_panel_w;
    info.panel_height = k_test_panel_h + 1;
    try std.testing.expect(!hal.epaper.ra8_epaper_geometry_agrees(&info, &cfg));

    try std.testing.expect(!hal.epaper.ra8_epaper_geometry_agrees(null, &cfg));
    try std.testing.expect(!hal.epaper.ra8_epaper_geometry_agrees(&info, null));
}
