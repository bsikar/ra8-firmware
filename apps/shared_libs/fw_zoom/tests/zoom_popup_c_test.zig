// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_zoom/tests/src/test_zoom_popup.c`.

const std = @import("std");
const c = @import("c");

const k_t_fb_w: u32 = 128;
const k_t_fb_h: u32 = 96;
const k_t_bar_h: u32 = 24;
const k_t_close_w: u32 = 56;
const k_t_strip_rows: u32 = 8;
const k_t_arena_cap: u32 = 16384;

const s_png_2x2 = [_]u8{
    137, 80,  78,  71,  13,  10,  26,  10,  0,   0,   0,   13,  73,  72,  68,  82,
    0,   0,   0,   2,   0,   0,   0,   2,   8,   2,   0,   0,   0,   253, 212, 154,
    115, 0,   0,   0,   22,  73,  68,  65,  84,  120, 156, 99,  248, 207, 192, 192,
    240, 159, 129, 145, 129, 225, 255, 255, 255, 12,  0,   30,  246, 4,   253, 9,
    237, 52,  62,  0,   0,   0,   0,   73,  69,  78,  68,  174, 66,  96,  130,
};

var s_fb: [k_t_fb_w * k_t_fb_h]u32 = @splat(0);
var s_row: [k_t_fb_w]u8 = @splat(0);
var s_strip: [k_t_fb_w * k_t_strip_rows]u8 = @splat(0);
var s_packed: [(k_t_fb_w * k_t_strip_rows) / 2]u8 = @splat(0);

fn scratch() c.zoom_scratch_t {
    return .{
        .row = &s_row,
        .row_cap = s_row.len,
        .strip = &s_strip,
        .strip_cap = s_strip.len,
        .@"packed" = &s_packed,
        .packed_cap = s_packed.len,
    };
}

fn bindFb() !void {
    @memset(&s_fb, 0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_gfx_init(&s_fb, @intCast(k_t_fb_w), @intCast(k_t_fb_h), c.k_ra8_gfx_format_argb8888),
    );
}

test "zoom_mem: init, bind, strided sub-rect read, and guards" {
    const k_img = [_]u8{
        1, 2, 3, 0xAA,
        4, 5, 6, 0xBB,
        7, 8, 9, 0xCC,
    };
    var ms = std.mem.zeroes(c.zoom_mem_src_t);
    var zs = std.mem.zeroes(c.zoom_source_t);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_mem_src_init(null, &k_img, 3, 3, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_mem_src_init(&ms, null, 3, 3, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_mem_src_init(&ms, &k_img, 0, 3, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_mem_src_init(&ms, &k_img, 3, 3, 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_mem_src_init(&ms, &k_img, 3, 3, 4));
    try std.testing.expectEqual(@as(u32, 4), ms.stride);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_mem_src_bind(null, &zs));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_mem_src_bind(&ms, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_mem_src_bind(&ms, &zs));
    try std.testing.expectEqual(@as(u32, 3), zs.width);
    try std.testing.expectEqual(@as(u32, 3), zs.height);

    var out: [6]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, zs.read.?(zs.ctx, 1, 1, 2, 2, &out, 3));
    try std.testing.expectEqual(@as(u8, 5), out[0]);
    try std.testing.expectEqual(@as(u8, 6), out[1]);
    try std.testing.expectEqual(@as(u8, 0), out[2]);
    try std.testing.expectEqual(@as(u8, 8), out[3]);
    try std.testing.expectEqual(@as(u8, 9), out[4]);

    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.zoom_mem_read(&ms, 2, 0, 2, 1, &out, 2));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_mem_read(&ms, 0, 0, 2, 1, &out, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_mem_read(null, 0, 0, 1, 1, &out, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_mem_read(&ms, 0, 0, 1, 1, null, 1));
}

test "zoom_popup: PNG gray8 -> render -> tap zoom/pan/settle/close" {
    var s_arena_buf: [k_t_arena_cap]u8 = @splat(0);
    var s_gray_fig: [64]u8 = @splat(0);
    var arena = std.mem.zeroes(c.ra8_img_arena_t);
    arena.base = &s_arena_buf;
    arena.cap = s_arena_buf.len;

    var fig_w: u32 = 0;
    var fig_h: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_img_decode_gray8(&arena, &s_png_2x2, s_png_2x2.len, &s_gray_fig, s_gray_fig.len, &fig_w, &fig_h),
    );
    try std.testing.expectEqual(@as(u32, 2), fig_w);
    try std.testing.expectEqual(@as(u32, 2), fig_h);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);

    var s_large: [160 * 120]u8 = @splat(0);
    for (0..120) |y| {
        for (0..160) |x| {
            s_large[y * 160 + x] = s_gray_fig[(y / 60) * 2 + (x / 80)];
        }
    }

    var ms = std.mem.zeroes(c.zoom_mem_src_t);
    var zs = std.mem.zeroes(c.zoom_source_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_mem_src_init(&ms, &s_large, 160, 120, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_mem_src_bind(&ms, &zs));

    var cfg = std.mem.zeroes(c.zoom_popup_cfg_t);
    cfg.src = zs;
    cfg.scratch = scratch();
    cfg.fb_w = @intCast(k_t_fb_w);
    cfg.fb_h = @intCast(k_t_fb_h);
    cfg.bar_h = @intCast(k_t_bar_h);
    cfg.close_w = @intCast(k_t_close_w);
    cfg.edge_band = 20;
    cfg.scale = 1;
    cfg.scale_max = 4;
    cfg.policy = c.k_zoom_policy_responsive;
    cfg.settle_ms = 200;
    cfg.focus_x = 80;
    cfg.focus_y = 60;

    var popup = std.mem.zeroes(c.zoom_popup_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_open(&popup, &cfg));
    try std.testing.expect(c.zoom_popup_active(&popup));

    try bindFb();
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_render(&popup));
    try std.testing.expectEqual(@as(u32, 0x00FFFFFF), s_fb[1 * k_t_fb_w + 120] & 0x00FFFFFF);
    try std.testing.expectEqual(@as(u32, 0x00000000), s_fb[(k_t_bar_h - 1) * k_t_fb_w + 120] & 0x00FFFFFF);
    try std.testing.expectEqual(@as(u32, 0x00000000), s_fb[5 * k_t_fb_w + 5] & 0x00FFFFFF);

    var pres = std.mem.zeroes(c.zoom_present_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_present(&popup, &pres));
    try std.testing.expect(pres.present);
    try std.testing.expectEqual(c.k_zoom_refresh_quality, pres.refresh);
    try std.testing.expectEqual(@as(i32, 0), pres.rect.y);
    try std.testing.expectEqual(@as(i32, @intCast(k_t_fb_h)), pres.rect.h);

    var status: [32]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_status(&popup, &status, status.len));
    try std.testing.expectEqualStrings("FIG 160x120 1x", std.mem.sliceTo(&status, 0));

    try std.testing.expectEqual(c.k_zoom_popup_zone_close, c.zoom_popup_zone_hit(&popup, 10, 10));
    try std.testing.expectEqual(c.k_zoom_popup_zone_none, c.zoom_popup_zone_hit(&popup, 100, 10));
    try std.testing.expectEqual(c.k_zoom_popup_zone_pan_up, c.zoom_popup_zone_hit(&popup, 64, 30));
    try std.testing.expectEqual(c.k_zoom_popup_zone_pan_down, c.zoom_popup_zone_hit(&popup, 64, 90));
    try std.testing.expectEqual(c.k_zoom_popup_zone_pan_left, c.zoom_popup_zone_hit(&popup, 10, 60));
    try std.testing.expectEqual(c.k_zoom_popup_zone_pan_right, c.zoom_popup_zone_hit(&popup, 118, 60));
    try std.testing.expectEqual(c.k_zoom_popup_zone_zoom, c.zoom_popup_zone_hit(&popup, 64, 60));

    var act: c.zoom_popup_action_t = c.k_zoom_popup_act_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_tap(&popup, 64, 60, 1000, &act));
    try std.testing.expectEqual(c.k_zoom_popup_act_redrawn, act);
    try std.testing.expectEqual(@as(u8, 2), popup.view.scale);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_status(&popup, &status, status.len));
    try std.testing.expectEqualStrings("FIG 160x120 2x", std.mem.sliceTo(&status, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_present(&popup, &pres));
    try std.testing.expect(pres.present);
    try std.testing.expectEqual(@as(i32, 0), pres.rect.y);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_tap(&popup, 10, 60, 1100, &act));
    try std.testing.expectEqual(c.k_zoom_popup_act_redrawn, act);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_present(&popup, &pres));
    try std.testing.expect(pres.present);
    try std.testing.expectEqual(c.k_zoom_refresh_fast, pres.refresh);
    try std.testing.expectEqual(@as(i32, @intCast(k_t_bar_h)), pres.rect.y);

    try std.testing.expect(!c.zoom_popup_tick(&popup, 1200));
    try std.testing.expect(c.zoom_popup_tick(&popup, 1300));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_present(&popup, &pres));
    try std.testing.expectEqual(c.k_zoom_refresh_quality, pres.refresh);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_tap(&popup, 12, 12, 1400, &act));
    try std.testing.expectEqual(c.k_zoom_popup_act_closed, act);
    try std.testing.expect(!c.zoom_popup_active(&popup));
}

test "zoom_popup: C ABI null/state guards and 1x max tap" {
    var popup = std.mem.zeroes(c.zoom_popup_t);
    var pres = std.mem.zeroes(c.zoom_present_t);
    var act: c.zoom_popup_action_t = c.k_zoom_popup_act_none;
    var buf: [8]u8 = @splat(0);

    try std.testing.expect(!c.zoom_popup_active(null));
    try std.testing.expect(!c.zoom_popup_tick(null, 0));
    try std.testing.expectEqual(c.k_zoom_popup_zone_none, c.zoom_popup_zone_hit(null, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_popup_open(null, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_popup_close(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_popup_tap(null, 0, 0, 0, &act));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_popup_present(null, &pres));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_popup_render(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_popup_status(null, &buf, buf.len));

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_popup_tap(&popup, 0, 0, 0, &act));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_popup_present(&popup, &pres));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_popup_render(&popup));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_popup_status(&popup, &buf, buf.len));

    var s_small: [16 * 16]u8 = @splat(0x40);
    var ms = std.mem.zeroes(c.zoom_mem_src_t);
    var zs = std.mem.zeroes(c.zoom_source_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_mem_src_init(&ms, &s_small, 16, 16, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_mem_src_bind(&ms, &zs));
    var cfg = std.mem.zeroes(c.zoom_popup_cfg_t);
    cfg.src = zs;
    cfg.scratch = scratch();
    cfg.fb_w = @intCast(k_t_fb_w);
    cfg.fb_h = @intCast(k_t_fb_h);
    cfg.scale = 1;
    cfg.scale_max = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_open(&popup, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.zoom_popup_status(&popup, &buf, 4));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_tap(&popup, 64, 64, 10, &act));
    try std.testing.expectEqual(c.k_zoom_popup_act_none, act);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_popup_close(&popup));
}
