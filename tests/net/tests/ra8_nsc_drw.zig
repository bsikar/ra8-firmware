// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for libs/security/ra8_nsc/src/ra8_nsc_drw.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const ra8_nsc = @import("ra8_nsc");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const t_drw_w: u16 = 64;
const t_drw_h: u16 = 32;

var nsc_fb: [@as(usize, t_drw_w) * @as(usize, t_drw_h)]u16 align(4) = @splat(0);

fn internalPrep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "ra8_nsc_drw: init, fill_rect, and deinit" {
    internalPrep();

    const valid_rect: ra8_nsc.DrwRect = .{
        .x = 4,
        .y = 2,
        .width_px = 16,
        .height_px = 8,
        .color_argb8888 = 0xFF1A_2530,
    };
    try std.testing.expectEqual(fw_err.not_initialized, ra8_nsc.ra8_nsc_drw_fill_rect(&valid_rect));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_drw_fill_rect(null));
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_drw_init(null, t_drw_h));

    var cfg: ra8_nsc.DrwConfig = .{
        .framebuffer_addr = 0,
        .pitch_px = t_drw_w,
        .format = ra8_regs.drw.ra8_drw_writefmt_rgb565,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_drw_init(&cfg, t_drw_h));

    cfg.framebuffer_addr = @intFromPtr(&nsc_fb[1]);
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_init(&cfg, t_drw_h));

    cfg.framebuffer_addr = @intFromPtr(&nsc_fb);
    cfg.pitch_px = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_init(&cfg, t_drw_h));
    cfg.pitch_px = t_drw_w;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_init(&cfg, 0));

    cfg.format = 0xFF;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_init(&cfg, t_drw_h));

    cfg.format = ra8_regs.drw.ra8_drw_writefmt_rgb565;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_drw_init(&cfg, t_drw_h));
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_drw_fill_rect(&valid_rect));
    try std.testing.expectEqual(valid_rect.color_argb8888, ra8_regs.drw.ra8_drw_reg32(ra8_regs.drw.ra8_drw_off_color1).*);
    const expected_size: u32 = (@as(u32, valid_rect.height_px) << @intCast(ra8_regs.drw.ra8_drw_size_height_pos)) |
        @as(u32, valid_rect.width_px);
    try std.testing.expectEqual(expected_size, ra8_regs.drw.ra8_drw_reg32(ra8_regs.drw.ra8_drw_off_size).*);

    const full_rect: ra8_nsc.DrwRect = .{
        .x = 0,
        .y = 0,
        .width_px = t_drw_w,
        .height_px = t_drw_h,
        .color_argb8888 = 0xFFFF_FFFF,
    };
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_drw_fill_rect(&full_rect));

    var bad = valid_rect;
    bad.x = -1;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_fill_rect(&bad));
    bad = valid_rect;
    bad.y = -1;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_fill_rect(&bad));
    bad = valid_rect;
    bad.width_px = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_fill_rect(&bad));
    bad = valid_rect;
    bad.x = @intCast(t_drw_w - 4);
    bad.width_px = 8;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_fill_rect(&bad));
    bad = valid_rect;
    bad.y = @intCast(t_drw_h - 4);
    bad.height_px = 8;
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_drw_fill_rect(&bad));

    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_drw_deinit());
    try std.testing.expectEqual(fw_err.not_initialized, ra8_nsc.ra8_nsc_drw_fill_rect(&valid_rect));
}
