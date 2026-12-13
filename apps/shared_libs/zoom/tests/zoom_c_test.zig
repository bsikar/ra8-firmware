// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/zoom/tests/src/test_zoom.c`.

const std = @import("std");
const c = @import("c");

const k_t_src_w: u16 = 64;
const k_t_src_h: u16 = 48;
const k_t_view_w: u16 = 32;
const k_t_view_h: u16 = 16;
const k_t_fb_w: u16 = 48;
const k_t_fb_h: u16 = 32;
const k_t_dst_x: u16 = 8;
const k_t_dst_y: u16 = 4;
const k_t_strip: u16 = 4;
const k_t_settle: u16 = 100;

const k_t_huge_dim: u32 = 1000000;
const k_t_big_delta: i32 = 1000000;
const k_t_byte_mask: u32 = 0xFF;
const k_t_off_scale: u8 = 200;
const k_t_over_max: u8 = 5;
const k_t_axis_a: i32 = 10;
const k_t_axis_b: i32 = 40;
const k_t_axis_off: i32 = 1000;
const k_t_narrow_w: u16 = 16;
const k_t_narrow_d0: u16 = 8;
const k_t_narrow_d1: u16 = 24;

var s_fb: [k_t_fb_w * k_t_fb_h]u32 = @splat(0);
var s_reads: u32 = 0;
var s_fail_on: u32 = 0;

var s_row: [k_t_view_w]u8 = @splat(0);
var s_strip: [k_t_view_w * k_t_strip]u8 = @splat(0);
var s_packed: [(k_t_view_w * k_t_strip) / 2]u8 = @splat(0);

fn tSample(x: u32, y: u32) u8 {
    return @intCast(((y * k_t_src_w) + x) & k_t_byte_mask);
}

fn tRead(
    ctx: ?*anyopaque,
    x: u32,
    y: u32,
    w: u32,
    h: u32,
    out: [*c]u8,
    out_stride: u32,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    s_reads += 1;
    if (s_reads == s_fail_on) {
        return c.k_ra8_err_hw_error;
    }
    std.debug.assert((x + w) <= k_t_src_w);
    std.debug.assert((y + h) <= k_t_src_h);
    for (0..h) |r| {
        for (0..w) |col| {
            out[r * out_stride + col] = tSample(x + @as(u32, @intCast(col)), y + @as(u32, @intCast(r)));
        }
    }
    return c.k_ra8_ok;
}

fn makeSrc(src: *c.zoom_source_t, w: u32, h: u32) !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_source_init(src, tRead, null, w, h));
}

fn makeCfg(cfg: *c.zoom_view_cfg_t, src: *const c.zoom_source_t) void {
    cfg.* = std.mem.zeroes(c.zoom_view_cfg_t);
    cfg.src = src.*;
    cfg.scratch = .{
        .row = &s_row,
        .row_cap = s_row.len,
        .strip = &s_strip,
        .strip_cap = s_strip.len,
        .@"packed" = &s_packed,
        .packed_cap = s_packed.len,
    };
    cfg.dst = .{
        .x = k_t_dst_x,
        .y = k_t_dst_y,
        .w = k_t_view_w,
        .h = k_t_view_h,
    };
    cfg.scale = c.k_zoom_scale_min;
    cfg.scale_max = c.k_zoom_scale_max;
    cfg.policy = c.k_zoom_policy_responsive;
    cfg.settle_ms = k_t_settle;
}

fn bindFb() !void {
    @memset(&s_fb, 0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gfx_init(&s_fb, k_t_fb_w, k_t_fb_h, c.k_ra8_gfx_format_argb8888),
    );
}

fn fbGray(x: i32, y: i32) u8 {
    const idx = @as(usize, @intCast(y)) * k_t_fb_w + @as(usize, @intCast(x));
    return @intCast(s_fb[idx] & k_t_byte_mask);
}

test "source_init_validates" {
    var src = std.mem.zeroes(c.zoom_source_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_source_init(null, tRead, null, 1, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_source_init(&src, null, null, 1, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_source_init(&src, tRead, null, k_t_src_w, k_t_src_h));
    try std.testing.expectEqual(@as(u32, k_t_src_w), src.width);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_source_init(&src, tRead, null, 0, k_t_src_h));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_source_init(&src, tRead, null, k_t_src_w, k_t_huge_dim));
}

test "view_open_validates" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_open(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_open(&v, null));

    makeCfg(&cfg, &src);
    cfg.scale = 2;
    cfg.scale_max = 4;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expect(c.zoom_view_active(&v));

    makeCfg(&cfg, &src);
    cfg.scratch.strip = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_open(&v, &cfg));
    try std.testing.expect(!c.zoom_view_active(&v));

    makeCfg(&cfg, &src);
    cfg.dst.w = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.dst.h = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.src.width = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.src.height = k_t_huge_dim;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.scratch.row_cap = 4;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.scratch.strip_cap = 4;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.scratch.packed_cap = 1;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.scale_max = k_t_off_scale;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.scale = k_t_over_max;
    cfg.scale_max = 4;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_view_open(&v, &cfg));

    makeCfg(&cfg, &src);
    cfg.scale = 0;
    cfg.scale_max = 0;
    cfg.settle_ms = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expectEqual(@as(u8, c.k_zoom_scale_min), v.scale);
    try std.testing.expectEqual(@as(u8, c.k_zoom_scale_max), v.scale_max);
    try std.testing.expectEqual(@as(u16, c.k_zoom_settle_ms_default), v.settle_ms);
}

test "view_active_and_close" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expect(c.zoom_view_active(&v));
    try std.testing.expect(!c.zoom_view_active(null));

    var drained = std.mem.zeroes(c.zoom_present_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &drained));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 0, 0, 10));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &drained));
    try std.testing.expect(!drained.present);
    const held_x = v.anchor_x;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_invalidate(null, 10));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_invalidate(&v, 10));
    try std.testing.expectEqual(held_x, v.anchor_x);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &drained));
    try std.testing.expect(drained.present);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_close(null));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_close(&v));
    try std.testing.expect(!c.zoom_view_active(&v));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_close(&v));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_pan(&v, 1, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_pan_dir(&v, c.k_zoom_pan_left, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_set_scale(&v, 2, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_render(&v));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_invalidate(&v, 0));
    var win = std.mem.zeroes(c.ra8_ui_rect_t);
    var plan = std.mem.zeroes(c.zoom_present_t);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_window(&v, &win));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_present(&v, &plan));
    try std.testing.expect(!c.zoom_view_tick(&v, @as(u32, k_t_settle) * 4));
}

test "rebind_keeps_zoom" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_set_scale(&v, 4, 0, 0, 0));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_rebind(&v, null, 0));
    var bad = src;
    bad.read = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_rebind(&v, &bad, 0));

    var next = std.mem.zeroes(c.zoom_source_t);
    try makeSrc(&next, k_t_src_w, k_t_src_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_rebind(&v, &next, 1));
    try std.testing.expectEqual(@as(u8, 4), v.scale);

    var zero_w = next;
    zero_w.width = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_view_rebind(&v, &zero_w, 1));
    var huge_h = next;
    huge_h.height = k_t_huge_dim;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.zoom_view_rebind(&v, &huge_h, 1));

    var shorter = std.mem.zeroes(c.zoom_source_t);
    try makeSrc(&shorter, k_t_src_w, k_t_view_h);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_rebind(&v, &shorter, 2));
    var win = std.mem.zeroes(c.ra8_ui_rect_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_window(&v, &win));
    try std.testing.expect((win.y + win.h) <= @as(i32, k_t_view_h));

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_close(&v));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_rebind(&v, &next, 3));
}

test "set_scale_keeps_focus" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    cfg.scale_max = 4;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_set_scale(null, 2, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.zoom_view_set_scale(&v, 0, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.zoom_view_set_scale(&v, 9, 0, 0, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 8, 8, 0));
    var before = std.mem.zeroes(c.ra8_ui_rect_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_window(&v, &before));
    const focus_x: i32 = @as(i32, k_t_dst_x) + @divTrunc(@as(i32, k_t_view_w), 2);
    const focus_y: i32 = @as(i32, k_t_dst_y) + @divTrunc(@as(i32, k_t_view_h), 2);
    const held_x: i32 = before.x + @divTrunc(@as(i32, k_t_view_w), 2);
    const held_y: i32 = before.y + @divTrunc(@as(i32, k_t_view_h), 2);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_set_scale(&v, 2, focus_x, focus_y, 1));
    try std.testing.expectEqual(@as(u8, 2), v.scale);
    var after = std.mem.zeroes(c.ra8_ui_rect_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_window(&v, &after));
    try std.testing.expectEqual(held_x, after.x + @divTrunc(@divTrunc(@as(i32, k_t_view_w), 2), 2));
    try std.testing.expectEqual(held_y, after.y + @divTrunc(@divTrunc(@as(i32, k_t_view_h), 2), 2));

    var drain = std.mem.zeroes(c.zoom_present_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &drain));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_set_scale(&v, 2, focus_x, focus_y, 2));
    var none = std.mem.zeroes(c.zoom_present_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &none));
    try std.testing.expect(!none.present);
}

test "scale_cycle_ladder" {
    try std.testing.expectEqual(@as(u8, 2), c.zoom_scale_cycle(1, 1, 4));
    try std.testing.expectEqual(@as(u8, 4), c.zoom_scale_cycle(2, 1, 4));
    try std.testing.expectEqual(@as(u8, 1), c.zoom_scale_cycle(4, 1, 4));
    try std.testing.expectEqual(@as(u8, 2), c.zoom_scale_cycle(1, 1, 3));
    try std.testing.expectEqual(@as(u8, 3), c.zoom_scale_cycle(2, 1, 3));
    try std.testing.expectEqual(@as(u8, 1), c.zoom_scale_cycle(3, 1, 3));
    try std.testing.expectEqual(@as(u8, c.k_zoom_scale_min), c.zoom_scale_cycle(0, 0, 0));
    try std.testing.expectEqual(@as(u8, 4), c.zoom_scale_cycle(0, 4, 8));
    try std.testing.expectEqual(@as(u8, 5), c.zoom_scale_cycle(9, 5, 2));
}

test "pan_clamps_and_marks_dirty" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_pan(null, 0, 0, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 8, 8, 0));
    var plan = std.mem.zeroes(c.zoom_present_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 0, 0, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expect(!plan.present);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 4, 0, 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expect(plan.present);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 0, 4, 3));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expect(plan.present);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, k_t_big_delta, k_t_big_delta, 4));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    var win = std.mem.zeroes(c.ra8_ui_rect_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_window(&v, &win));
    try std.testing.expectEqual(@as(i32, k_t_src_w), win.x + win.w);
    try std.testing.expectEqual(@as(i32, k_t_src_h), win.y + win.h);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, k_t_big_delta, k_t_big_delta, 5));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expect(!plan.present);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, -k_t_big_delta, -k_t_big_delta, 6));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_window(&v, &win));
    try std.testing.expectEqual(@as(i32, 0), win.x);
    try std.testing.expectEqual(@as(i32, 0), win.y);
}

test "pan_dir_steps_with_overlap" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_pan_dir(null, c.k_zoom_pan_left, 0));

    const before = v.anchor_x;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan_dir(&v, c.k_zoom_pan_none, 0));
    try std.testing.expectEqual(before, v.anchor_x);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan_dir(&v, c.k_zoom_pan_right, 1));
    try std.testing.expectEqual(@as(i32, k_t_view_w) - @divTrunc(@as(i32, k_t_view_w), 8), v.anchor_x);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan_dir(&v, c.k_zoom_pan_left, 2));
    try std.testing.expectEqual(@as(i32, 0), v.anchor_x);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan_dir(&v, c.k_zoom_pan_down, 3));
    try std.testing.expectEqual(@as(i32, k_t_view_h) - @divTrunc(@as(i32, k_t_view_h), 8), v.anchor_y);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan_dir(&v, c.k_zoom_pan_up, 4));
    try std.testing.expectEqual(@as(i32, 0), v.anchor_y);
}

test "tick_settles_to_quality" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expect(!c.zoom_view_tick(null, 0));

    var plan = std.mem.zeroes(c.zoom_present_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expectEqual(c.k_zoom_refresh_quality, plan.refresh);
    try std.testing.expectEqual(@as(i32, k_t_view_w), plan.rect.w);

    try std.testing.expect(!c.zoom_view_tick(&v, @as(u32, k_t_settle) * 10));

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 4, 0, 1000));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expectEqual(c.k_zoom_refresh_fast, plan.refresh);
    try std.testing.expect(!c.zoom_view_tick(&v, 1000 + k_t_settle - 1));
    try std.testing.expect(c.zoom_view_tick(&v, 1000 + k_t_settle));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expect(plan.present);
    try std.testing.expectEqual(c.k_zoom_refresh_quality, plan.refresh);
    try std.testing.expect(!c.zoom_view_tick(&v, 1000 + @as(u32, k_t_settle) * 4));

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 4, 0, 2000));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_close(&v));
    try std.testing.expect(!c.zoom_view_tick(&v, 2000 + @as(u32, k_t_settle) * 4));

    makeCfg(&cfg, &src);
    cfg.policy = c.k_zoom_policy_quality;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 4, 0, 3000));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_present(&v, &plan));
    try std.testing.expectEqual(c.k_zoom_refresh_quality, plan.refresh);
    try std.testing.expect(!c.zoom_view_tick(&v, 3000 + @as(u32, k_t_settle) * 4));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_present(&v, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_present(null, &plan));
}

test "window_reports_visible_source" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    var win = std.mem.zeroes(c.ra8_ui_rect_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_window(&v, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_window(null, &win));

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_window(&v, &win));
    try std.testing.expectEqual(@as(i32, 0), win.x);
    try std.testing.expectEqual(@as(i32, k_t_view_w), win.w);
    try std.testing.expectEqual(@as(i32, k_t_view_h), win.h);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_set_scale(&v, 4, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_window(&v, &win));
    try std.testing.expectEqual(@divTrunc(@as(i32, k_t_view_w), 4), win.w);
    try std.testing.expectEqual(@divTrunc(@as(i32, k_t_view_h), 4), win.h);

    var tiny = std.mem.zeroes(c.zoom_source_t);
    try makeSrc(&tiny, 8, 8);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_set_scale(&v, 1, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_rebind(&v, &tiny, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_window(&v, &win));
    try std.testing.expectEqual(@as(i32, 0), win.x);
    try std.testing.expectEqual(@as(i32, 8), win.w);
    try std.testing.expectEqual(@as(i32, 8), win.h);
    try std.testing.expect(v.anchor_x < 0);
}

test "axis_resolves_geometry" {
    var ax = std.mem.zeroes(c.zoom_axis_t);

    c.priv_zoom_axis(k_t_axis_a, k_t_view_w, 1, k_t_src_w, &ax);
    try std.testing.expectEqual(@as(i32, 0), ax.d0);
    try std.testing.expectEqual(@as(i32, k_t_view_w), ax.d1);
    try std.testing.expectEqual(@as(u32, @intCast(k_t_axis_a)), ax.s0);
    try std.testing.expectEqual(@as(u32, k_t_view_w), ax.count);

    c.priv_zoom_axis(k_t_axis_b, k_t_view_w, 4, k_t_src_w, &ax);
    try std.testing.expectEqual(@as(u32, @intCast(k_t_axis_a)), ax.s0);
    try std.testing.expectEqual(@as(u32, k_t_view_w / 4), ax.count);

    c.priv_zoom_axis(-@as(i32, k_t_narrow_d0), k_t_view_w, 1, k_t_narrow_w, &ax);
    try std.testing.expectEqual(@as(i32, k_t_narrow_d0), ax.d0);
    try std.testing.expectEqual(@as(i32, k_t_narrow_d1), ax.d1);
    try std.testing.expectEqual(@as(u32, 0), ax.s0);
    try std.testing.expectEqual(@as(u32, k_t_narrow_w), ax.count);

    c.priv_zoom_axis(k_t_axis_off, k_t_view_w, 1, k_t_src_w, &ax);
    try std.testing.expectEqual(@as(i32, 0), ax.d0);
    try std.testing.expectEqual(@as(i32, 0), ax.d1);
    try std.testing.expectEqual(@as(u32, 0), ax.count);
}

test "render_magnifies_and_dithers" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try bindFb();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.zoom_view_render(null));

    s_reads = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&v));
    for (0..k_t_view_h) |r| {
        for (0..k_t_view_w) |col| {
            const ri: i32 = @intCast(r);
            const ci: i32 = @intCast(col);
            const level = c.ra8_gfx_dither_gray4_level(tSample(@intCast(col), @intCast(r)), ci, ri);
            const want: u8 = (level << 4) | level;
            try std.testing.expectEqual(want, fbGray(@as(i32, k_t_dst_x) + ci, @as(i32, k_t_dst_y) + ri));
        }
    }
    try std.testing.expectEqual(@as(u32, k_t_view_h), s_reads);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_set_scale(&v, 2, k_t_dst_x, k_t_dst_y, 0));
    s_reads = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&v));
    try std.testing.expectEqual(@as(u32, k_t_view_h / 2), s_reads);
    for (0..k_t_view_h) |r| {
        for (0..k_t_view_w) |col| {
            const ri: i32 = @intCast(r);
            const ci: i32 = @intCast(col);
            const source_x = @divFloor(v.anchor_x + ci, 2);
            const source_y = @divFloor(v.anchor_y + ri, 2);
            const sample = tSample(@intCast(source_x), @intCast(source_y));
            const level = c.ra8_gfx_dither_gray4_level(sample, v.anchor_x + ci, v.anchor_y + ri);
            const want: u8 = (level << 4) | level;
            try std.testing.expectEqual(want, fbGray(@as(i32, k_t_dst_x) + ci, @as(i32, k_t_dst_y) + ri));
        }
    }

    var small = std.mem.zeroes(c.zoom_source_t);
    try makeSrc(&small, 8, 8);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_set_scale(&v, 1, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_rebind(&v, &small, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&v));
    const bg_level = c.ra8_gfx_dither_gray4_level(@intCast(c.k_zoom_bg_gray), 0, 0);
    const bg: u8 = (bg_level << 4) | bg_level;
    try std.testing.expectEqual(bg, fbGray(k_t_dst_x, k_t_dst_y));
    try std.testing.expectEqual(bg, fbGray(@as(i32, k_t_dst_x) + k_t_view_w - 1, @as(i32, k_t_dst_y) + k_t_view_h - 1));

    var broken = v;
    broken.strip_rows = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.zoom_view_render(&broken));

    var adrift = v;
    adrift.anchor_x = k_t_axis_off;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&adrift));
    const off_level = c.ra8_gfx_dither_gray4_level(@intCast(c.k_zoom_bg_gray), 0, 0);
    try std.testing.expectEqual(
        (off_level << 4) | off_level,
        fbGray(@as(i32, k_t_dst_x) + k_t_view_w / 2, @as(i32, k_t_dst_y) + k_t_view_h / 2),
    );
}

test "render_propagates_source_failure" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try bindFb();

    s_reads = 0;
    s_fail_on = 3;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.zoom_view_render(&v));
    s_fail_on = 0;

    s_reads = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&v));
    try std.testing.expectEqual(@as(u32, k_t_view_h), s_reads);
}

test "dither_phase_is_pan_stable" {
    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);
    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try bindFb();

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&v));
    const before = fbGray(@as(i32, k_t_dst_x) + 20, @as(i32, k_t_dst_y) + 10);

    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_pan(&v, 7, 3, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&v));
    const after = fbGray((@as(i32, k_t_dst_x) + 20) - 7, (@as(i32, k_t_dst_y) + 10) - 3);
    try std.testing.expectEqual(before, after);
}

test "render_tone_curve_routed" {
    const k_t_curve: c.ra8_gfx_tone_lut_t = .{
        .level_gray8 = .{ 0, 40, 80, 120, 150, 175, 195, 210, 220, 228, 236, 242, 247, 251, 254, 255 },
    };
    var curve_map = std.mem.zeroes(c.ra8_gfx_tone_map_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gfx_tone_prepare(&k_t_curve, &curve_map));

    var src = std.mem.zeroes(c.zoom_source_t);
    var cfg = std.mem.zeroes(c.zoom_view_cfg_t);
    var v = std.mem.zeroes(c.zoom_view_t);
    try makeSrc(&src, k_t_src_w, k_t_src_h);

    makeCfg(&cfg, &src);
    cfg.tone = &curve_map;
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expectEqual(@as(?*const c.ra8_gfx_tone_map_t, &curve_map), v.tone);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&v));
    var s_tone_fb: [k_t_fb_w * k_t_fb_h]u32 = @splat(0);
    @memcpy(&s_tone_fb, &s_fb);

    makeCfg(&cfg, &src);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_open(&v, &cfg));
    try std.testing.expect(v.tone == null);
    try std.testing.expectEqual(c.k_ra8_ok, c.zoom_view_render(&v));

    var routed: u32 = 0;
    for (0..k_t_view_h) |r| {
        for (0..k_t_view_w) |col| {
            const ri: i32 = @intCast(r);
            const ci: i32 = @intCast(col);
            const fb_x: usize = @intCast(@as(i32, k_t_dst_x) + ci);
            const fb_y: usize = @intCast(@as(i32, k_t_dst_y) + ri);
            const sample = tSample(@intCast(v.anchor_x + ci), @intCast(v.anchor_y + ri));
            const flat = c.ra8_gfx_dither_gray4_level(sample, v.anchor_x + ci, v.anchor_y + ri);
            const toned = c.ra8_gfx_dither_gray4_level_tone(&curve_map, sample, v.anchor_x + ci, v.anchor_y + ri);
            const flat_g8: u32 = (@as(u32, flat) << 4) | flat;
            const toned_g8: u32 = (@as(u32, toned) << 4) | toned;
            if (toned_g8 != flat_g8) routed += 1;
            try std.testing.expectEqual((toned_g8 << 16) | (toned_g8 << 8) | toned_g8, s_tone_fb[fb_y * k_t_fb_w + fb_x]);
            try std.testing.expectEqual((flat_g8 << 16) | (flat_g8 << 8) | flat_g8, s_fb[fb_y * k_t_fb_w + fb_x]);
        }
    }
    try std.testing.expect(routed > 0);
}
