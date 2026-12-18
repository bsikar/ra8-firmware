// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_drw_mve.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_t_fb_addr: u32 = c.k_ra8_board_sdram_base;
const k_t_tex_addr: u32 = c.k_ra8_board_sdram_base + 0x100000;
const k_t_view_w: u32 = 1024;
const k_t_band_h: u32 = 280;
const k_t_small_w: u32 = 32;
const k_t_small_h: u32 = 24;
const k_t_fill_col: u32 = 0xFF112233;
const k_t_budget: u32 = 64;
const k_t_max_test_px: usize = 80;

fn reg32(off: soc.drw.ra8_drw_off_t) *volatile u32 {
    return @ptrCast(soc.drw.ra8_drw_reg32(off));
}

fn prepDrw(pitch_px: u16) !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const cfg: c.ra8_drw_config_t = .{
        .framebuffer_addr = k_t_fb_addr,
        .pitch_px = pitch_px,
        .format = soc.drw.k_ra8_drw_writefmt_rgb565,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_init(&cfg));
}

fn refRgb565(r: u8, g: u8, b: u8) u16 {
    return @intCast(((@as(u32, r >> 3) << 11) | (@as(u32, g >> 2) << 5) | @as(u32, b >> 3)));
}

test "drw_mve: TEXMASK [31:11] packing and bounds" {
    try prepDrw(@intCast(k_t_view_w));

    var tex: c.ra8_drw_texture_t = .{
        .base_addr = k_t_tex_addr,
        .pitch_px = @intCast(k_t_view_w),
        .u_mask = @intCast(k_t_view_w - 1),
        .v_mask = k_t_view_w * (k_t_band_h - 1),
        .format = soc.drw.k_ra8_drw_readfmt_rgb565,
        .clamp_x = true,
        .clamp_y = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_texture(&tex));
    const expected: u32 = (tex.v_mask << soc.drw.k_ra8_drw_texmask_vmask_pos) | @as(u32, tex.u_mask);
    try std.testing.expectEqual(expected, reg32(soc.drw.k_ra8_drw_off_texmask).*);

    tex.pitch_px = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_set_texture(&tex));
    tex.pitch_px = @intCast(k_t_view_w);
    tex.u_mask = @intCast(soc.drw.k_ra8_drw_texmask_umask_max + 1);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_set_texture(&tex));
    tex.u_mask = @intCast(k_t_view_w - 1);
    tex.v_mask = soc.drw.k_ra8_drw_texmask_vmask_max + 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_drw_set_texture(&tex));
}

test "drw_mve: blit_textured_subrect HUM registers and Copy reset" {
    try prepDrw(@intCast(k_t_view_w));

    const fill: c.ra8_drw_rect_t = .{
        .x = 0,
        .y = 0,
        .width_px = 4,
        .height_px = 4,
        .color_argb8888 = k_t_fill_col,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_fill_rect(&fill));

    const rect: c.ra8_drw_rect_t = .{
        .x = 10,
        .y = 20,
        .width_px = 64,
        .height_px = 32,
        .color_argb8888 = k_t_fill_col,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_drw_blit_textured_subrect(&rect, 0, 0));

    const tex: c.ra8_drw_texture_t = .{
        .base_addr = k_t_tex_addr,
        .pitch_px = 256,
        .u_mask = 255,
        .v_mask = 256 * 127,
        .format = soc.drw.k_ra8_drw_readfmt_rgb565,
        .clamp_x = true,
        .clamp_y = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_set_texture(&tex));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_drw_blit_textured_subrect(&rect, @intCast(soc.drw.k_ra8_drw_texmask_umask_max + 1), 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_drw_blit_textured_subrect(&rect, 0, @intCast(soc.drw.k_ra8_drw_max_height_px)),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_drw_blit_textured_subrect(&rect, 12, 45));
    try std.testing.expectEqual(@as(u32, 12) * soc.drw.k_ra8_drw_subpixel_unit, reg32(soc.drw.k_ra8_drw_off_lustart).*);
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_subpixel_unit), reg32(soc.drw.k_ra8_drw_off_luxadd).*);
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_luyadd).*);
    try std.testing.expectEqual(@as(u32, 45) * 256, reg32(soc.drw.k_ra8_drw_off_lvstarti).*);
    try std.testing.expectEqual(@as(u32, 256), reg32(soc.drw.k_ra8_drw_off_lvyaddi).*);
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_colorize_copy_color1), reg32(soc.drw.k_ra8_drw_off_color1).*);
    try std.testing.expectEqual(@as(u32, soc.drw.k_ra8_drw_colorize_copy_color2), reg32(soc.drw.k_ra8_drw_off_color2).*);
}

test "drw_mve: 1D rgb888/gray8/rgba8888 to rgb565 parity" {
    const k_lens = [_]u32{ 0, 1, 7, 8, 9, 15, 16, 17, 65 };
    var src: [k_t_max_test_px * 4]u8 = undefined;
    var dst: [k_t_max_test_px]u16 = undefined;

    for (&src, 0..) |*byte, i| {
        byte.* = @truncate((i * 37 + 13) & 0xFF);
    }
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_mve_rgb888_to_rgb565(null, &dst, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_mve_rgb888_to_rgb565(&src, null, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_mve_gray8_to_rgb565(null, &dst, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_mve_gray8_to_rgb565(&src, null, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_mve_rgba8888_to_rgb565(null, &dst, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.drw.ra8_drw_mve_rgba8888_to_rgb565(&src, null, 4));

    for (k_lens) |n| {
        try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_rgb888_to_rgb565(&src, &dst, n));
        for (0..n) |i| {
            try std.testing.expectEqual(refRgb565(src[i * 3], src[(i * 3) + 1], src[(i * 3) + 2]), dst[i]);
        }
        try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_gray8_to_rgb565(&src, &dst, n));
        for (0..n) |i| {
            try std.testing.expectEqual(refRgb565(src[i], src[i], src[i]), dst[i]);
        }
        try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_rgba8888_to_rgb565(&src, &dst, n));
        for (0..n) |i| {
            try std.testing.expectEqual(refRgb565(src[i * 4], src[(i * 4) + 1], src[(i * 4) + 2]), dst[i]);
        }
    }
}

test "drw_mve: 2D strided sub-rect convert across bpp 1..4" {
    var src: [24 * 16 * 4]u8 = undefined;
    var dst: [16 * 16]u16 = undefined;
    for (&src, 0..) |*byte, i| {
        byte.* = @truncate((i * 19 + 5) & 0xFF);
    }
    const bpps = [_]u8{ 1, 2, 3, 4 };
    for (bpps) |bpp| {
        const conv: hal.drw.RectConv = .{
            .src = &src,
            .dst = &dst,
            .src_stride_px = 24,
            .dst_stride_px = 16,
            .src_x = 5,
            .src_y = 3,
            .width_px = 13,
            .height_px = 7,
            .src_bpp = bpp,
        };
        try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_convert_rect_to_rgb565(&conv));
        for (0..conv.height_px) |r| {
            for (0..conv.width_px) |col| {
                const soff = (((3 + r) * 24) + (5 + col)) * @as(usize, bpp);
                const got = dst[(r * 16) + col];
                if (bpp == 1) {
                    try std.testing.expectEqual(refRgb565(src[soff], src[soff], src[soff]), got);
                } else if (bpp == 2) {
                    const expected: u16 = @as(u16, src[soff]) | (@as(u16, src[soff + 1]) << 8);
                    try std.testing.expectEqual(expected, got);
                } else {
                    try std.testing.expectEqual(refRgb565(src[soff], src[soff + 1], src[soff + 2]), got);
                }
            }
        }
    }
    var bad: hal.drw.RectConv = .{
        .src = &src,
        .dst = &dst,
        .src_stride_px = 10,
        .dst_stride_px = 10,
        .src_x = 0,
        .src_y = 0,
        .width_px = 11,
        .height_px = 2,
        .src_bpp = 3,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_mve_convert_rect_to_rgb565(&bad));
    bad.width_px = 4;
    bad.src_bpp = 5;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_mve_convert_rect_to_rgb565(&bad));
}

test "drw_mve: band blit clipping, chunked staging, zero-copy rgb565" {
    try prepDrw(64);

    var src: [k_t_small_w * k_t_small_h * 3]u8 = undefined;
    var stage: [k_t_small_w * 4]u16 = undefined;
    var fb: [64 * 32]u16 = @splat(0);
    for (&src, 0..) |*byte, i| {
        byte.* = @truncate((i * 41 + 7) & 0xFF);
    }

    reg32(soc.drw.k_ra8_drw_off_origin).* = 0;
    var job: hal.drw.BandBlit = .{
        .src_pixels = &src,
        .src_w = @intCast(k_t_small_w),
        .src_h = @intCast(k_t_small_h),
        .src_bpp = @intCast(hal.drw.px_bpp_rgb888),
        .dst_x = 0,
        .dst_y = -40,
        .view_w = 64,
        .view_h = 32,
        .stage_565 = &stage,
        .stage_cap_px = @intCast(k_t_small_w * 4),
        .stage_tex_addr = k_t_tex_addr,
        .fb_ptr = &fb,
        .fb_pitch_px = 64,
        .poll_budget = k_t_budget,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_blit_band(&job));
    try std.testing.expectEqual(@as(u32, 0), reg32(soc.drw.k_ra8_drw_off_origin).*);

    job.dst_x = 8;
    job.dst_y = -14;
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_blit_band(&job));
    try std.testing.expectEqual(k_t_tex_addr, reg32(soc.drw.k_ra8_drw_off_texorigin).*);
    try std.testing.expectEqual(k_t_small_w, reg32(soc.drw.k_ra8_drw_off_lvyaddi).*);
    try std.testing.expectEqual(
        @as(u32, 0),
        reg32(soc.drw.k_ra8_drw_off_control2).* & @as(u32, soc.drw.k_ra8_drw_control2_textureenable),
    );

    job.src_bpp = @intCast(hal.drw.px_bpp_rgb565);
    job.stage_565 = null;
    job.src_tex_addr = k_t_tex_addr;
    job.dst_x = -4;
    job.dst_y = -5;
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_blit_band(&job));
    try std.testing.expectEqual(@as(u32, 4) * soc.drw.k_ra8_drw_subpixel_unit, reg32(soc.drw.k_ra8_drw_off_lustart).*);
    try std.testing.expectEqual(@as(u32, 5) * k_t_small_w, reg32(soc.drw.k_ra8_drw_off_lvstarti).*);
    try std.testing.expectEqual(false, hal.drw.ra8_drw_mve_is_hardware_enabled());
}

test "drw_mve MC/DC: zero-copy vs staged selection" {
    try prepDrw(32);
    var src: [16 * 4 * 3]u8 = @splat(0);
    var stage: [16 * 4]u16 = @splat(0);
    var job: hal.drw.BandBlit = .{
        .src_pixels = &src,
        .src_w = 16,
        .src_h = 4,
        .src_bpp = @intCast(hal.drw.px_bpp_rgb565),
        .dst_x = 0,
        .dst_y = 0,
        .view_w = 32,
        .view_h = 16,
        .stage_565 = null,
        .stage_cap_px = 64,
        .stage_tex_addr = k_t_tex_addr,
        .src_tex_addr = k_t_fb_addr + 0x1000,
        .poll_budget = k_t_budget,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_blit_band(&job));
    try std.testing.expectEqual(k_t_fb_addr + 0x1000, reg32(soc.drw.k_ra8_drw_off_texorigin).*);

    job.src_bpp = @intCast(hal.drw.px_bpp_rgb888);
    job.stage_565 = &stage;
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_blit_band(&job));
    try std.testing.expectEqual(k_t_tex_addr, reg32(soc.drw.k_ra8_drw_off_texorigin).*);

    job.src_bpp = @intCast(hal.drw.px_bpp_rgb565);
    job.stage_565 = &stage;
    try std.testing.expectEqual(c.k_ra8_ok, hal.drw.ra8_drw_mve_blit_band(&job));
    try std.testing.expectEqual(k_t_tex_addr, reg32(soc.drw.k_ra8_drw_off_texorigin).*);

    job.stage_cap_px = 4;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, hal.drw.ra8_drw_mve_blit_band(&job));
    job.src_bpp = 5;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.drw.ra8_drw_mve_blit_band(&job));
}
