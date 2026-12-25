// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for libs/security/ra8_nsc/src/ra8_nsc_drw.

const std = @import("std");
const c = @import("net_api");

const k_t_drw_w: u16 = 64;
const k_t_drw_h: u16 = 32;

var s_nsc_fb: [@as(usize, k_t_drw_w) * @as(usize, k_t_drw_h)]u16 align(4) = @splat(0);

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "ra8_nsc_drw: init, fill_rect, and deinit" {
    internalPrep();

    const valid_rect: c.ra8_drw_rect_t = .{
        .x = 4,
        .y = 2,
        .width_px = 16,
        .height_px = 8,
        .color_argb8888 = 0xFF1A_2530,
    };
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_nsc_drw_fill_rect(&valid_rect));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_drw_fill_rect(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_drw_init(null, k_t_drw_h));

    var cfg: c.ra8_drw_config_t = .{
        .framebuffer_addr = 0,
        .pitch_px = k_t_drw_w,
        .format = c.k_ra8_drw_writefmt_rgb565,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_nsc_drw_init(&cfg, k_t_drw_h));

    cfg.framebuffer_addr = @intFromPtr(&s_nsc_fb[1]);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_init(&cfg, k_t_drw_h));

    cfg.framebuffer_addr = @intFromPtr(&s_nsc_fb);
    cfg.pitch_px = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_init(&cfg, k_t_drw_h));
    cfg.pitch_px = k_t_drw_w;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_init(&cfg, 0));

    cfg.format = 0xFF;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_init(&cfg, k_t_drw_h));

    cfg.format = c.k_ra8_drw_writefmt_rgb565;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_drw_init(&cfg, k_t_drw_h));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_drw_fill_rect(&valid_rect));
    try std.testing.expectEqual(valid_rect.color_argb8888, c.ra8_drw_reg32(c.k_ra8_drw_off_color1).*);
    const expected_size: u32 = (@as(u32, valid_rect.height_px) << @intCast(c.k_ra8_drw_size_height_pos)) |
        @as(u32, valid_rect.width_px);
    try std.testing.expectEqual(expected_size, c.ra8_drw_reg32(c.k_ra8_drw_off_size).*);

    const full_rect: c.ra8_drw_rect_t = .{
        .x = 0,
        .y = 0,
        .width_px = k_t_drw_w,
        .height_px = k_t_drw_h,
        .color_argb8888 = 0xFFFF_FFFF,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_drw_fill_rect(&full_rect));

    var bad = valid_rect;
    bad.x = -1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_fill_rect(&bad));
    bad = valid_rect;
    bad.y = -1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_fill_rect(&bad));
    bad = valid_rect;
    bad.width_px = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_fill_rect(&bad));
    bad = valid_rect;
    bad.x = @intCast(k_t_drw_w - 4);
    bad.width_px = 8;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_fill_rect(&bad));
    bad = valid_rect;
    bad.y = @intCast(k_t_drw_h - 4);
    bad.height_px = 8;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_nsc_drw_fill_rect(&bad));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_drw_deinit());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_nsc_drw_fill_rect(&valid_rect));
}
