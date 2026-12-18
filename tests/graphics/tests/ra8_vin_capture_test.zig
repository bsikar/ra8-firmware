// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_vin_capture.c`.

const std = @import("std");
const c = @import("graphics_test_compat");
const hal_vin = @import("ra8_hal_ext").vin(c);
const vin_util = @import("vin_test_util.zig").forC(c);

const k_ra8_vin_test_w: u16 = 640;
const k_ra8_vin_test_h: u16 = 480;
const k_ra8_vin_test_window_x: u16 = 16;
const k_ra8_vin_test_window_y: u16 = 8;
const k_ra8_vin_test_window_w: u16 = 320;
const k_ra8_vin_test_window_h: u16 = 240;

var s_vin_frame_count: u32 = 0;
var s_vin_frame_last_buf: ?*anyopaque = null;
var s_vin_frame_last_len: u32 = 0;
var s_vin_frame_last_ctx: ?*anyopaque = null;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn stubVinFrame(ctx: ?*anyopaque, buf: ?*anyopaque, len: u32) callconv(.c) void {
    s_vin_frame_count += 1;
    s_vin_frame_last_buf = buf;
    s_vin_frame_last_len = len;
    s_vin_frame_last_ctx = ctx;
}

test "vin init happy" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    try std.testing.expectEqual(@as(u32, 0), mc & c.k_ra8_vin_mc_me);
    try std.testing.expect((mc & c.k_ra8_vin_mc_bps) != 0);
    try std.testing.expectEqual(@as(u32, hal_vin.k_ra8_vin_input_rgb888) << 16, mc & c.k_ra8_vin_mc_inf);
    try std.testing.expectEqual(@as(u32, c.k_ra8_vin_im_odd_even) << 3, mc & c.k_ra8_vin_mc_im);

    try std.testing.expectEqual(@as(u32, vin_util.k_ra8_vin_test_stride), c.ra8_vin_reg32(c.k_ra8_vin_off_is).*);
    try std.testing.expectEqual(vin_util.k_ra8_vin_test_fb1, c.ra8_vin_reg32(c.k_ra8_vin_off_mb1).*);
    try std.testing.expectEqual(vin_util.k_ra8_vin_test_fb2, c.ra8_vin_reg32(c.k_ra8_vin_off_mb2).*);
    try std.testing.expectEqual(vin_util.k_ra8_vin_test_fb3, c.ra8_vin_reg32(c.k_ra8_vin_off_mb3).*);
    try std.testing.expectEqual(@as(u32, vin_util.k_ra8_vin_test_ie_mask), c.ra8_vin_reg32(c.k_ra8_vin_off_ie).*);
    try std.testing.expectEqual(@as(u32, vin_util.k_ra8_vin_test_si_val), c.ra8_vin_reg32(c.k_ra8_vin_off_si).*);
}

test "vin init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_vin.ra8_vin_init(null));
}

test "vin init zero stride" {
    prep();
    var cfg = vin_util.makeCfg();
    cfg.image_stride_px = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_init(&cfg));
}

test "vin init bad interlace mode" {
    prep();
    var cfg = vin_util.makeCfg();
    cfg.interlace_mode = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_init(&cfg));
}

test "vin init bad clp mode" {
    prep();
    var cfg = vin_util.makeCfg();
    cfg.pixel_clip_mode = 4;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_init(&cfg));
}

test "vin reset" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_reset());
    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    try std.testing.expectEqual(@as(u32, 0), mc & c.k_ra8_vin_mc_me);
}

test "vin capture_arm single" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_single));

    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    const fc = c.ra8_vin_reg32(c.k_ra8_vin_off_fc).*;
    try std.testing.expect((mc & c.k_ra8_vin_mc_me) != 0);
    try std.testing.expectEqual(@as(u32, 0), fc & c.k_ra8_vin_fc_cc);
}

test "vin capture_arm continuous" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous));

    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    const fc = c.ra8_vin_reg32(c.k_ra8_vin_off_fc).*;
    try std.testing.expect((mc & c.k_ra8_vin_mc_me) != 0);
    try std.testing.expect((fc & c.k_ra8_vin_fc_cc) != 0);
}

test "vin capture_arm field-skip" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous_field_skip),
    );
    const fc = c.ra8_vin_reg32(c.k_ra8_vin_off_fc).*;
    try std.testing.expect((fc & c.k_ra8_vin_fc_cc) != 0);
}

test "vin capture_arm invalid mode" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_capture_arm(0xFF));
}

test "vin capture_arm already running" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_single));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_single));
}

test "vin capture_disarm" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_stop());

    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    const fc = c.ra8_vin_reg32(c.k_ra8_vin_off_fc).*;
    const mtcstop = c.ra8_vin_reg32(c.k_ra8_vin_off_mtcstop).*;
    try std.testing.expectEqual(@as(u32, 0), mc & c.k_ra8_vin_mc_me);
    try std.testing.expectEqual(@as(u32, 0), fc & c.k_ra8_vin_fc_cc);
    try std.testing.expect((mtcstop & c.k_ra8_vin_mtcstop_req) != 0);
}

test "vin capture_disarm stuck AXI drain times out" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_arm(hal_vin.k_ra8_vin_capture_continuous));
    const mtc_reg = c.ra8_vin_reg32(c.k_ra8_vin_off_mtcstop);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(mtc_reg));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal_vin.ra8_vin_capture_stop());
    c.ra8_fake_mmio_reset();
}

test "vin capture_disarm idle" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal_vin.ra8_vin_capture_stop());
}

test "vin capture_start(buf,w,h,format) happy" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const buf: ?*anyopaque = @ptrFromInt(vin_util.k_ra8_vin_test_fb_alt);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_vin.ra8_vin_capture_start(buf, k_ra8_vin_test_w, k_ra8_vin_test_h, hal_vin.k_ra8_vin_input_rgb888),
    );
    try std.testing.expectEqual(vin_util.k_ra8_vin_test_fb_alt, c.ra8_vin_reg32(c.k_ra8_vin_off_mb1).*);
    try std.testing.expectEqual(@as(u32, k_ra8_vin_test_w), c.ra8_vin_reg32(c.k_ra8_vin_off_is).*);
    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    try std.testing.expect((mc & c.k_ra8_vin_mc_me) != 0);
}

test "vin capture_start NULL buf" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal_vin.ra8_vin_capture_start(null, k_ra8_vin_test_w, k_ra8_vin_test_h, hal_vin.k_ra8_vin_input_rgb888),
    );
}

test "vin capture_start bad geometry" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    const buf: ?*anyopaque = @ptrFromInt(vin_util.k_ra8_vin_test_fb_alt);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal_vin.ra8_vin_capture_start(buf, 0, k_ra8_vin_test_h, hal_vin.k_ra8_vin_input_rgb888),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal_vin.ra8_vin_capture_start(buf, k_ra8_vin_test_w, 0, hal_vin.k_ra8_vin_input_rgb888),
    );
}

test "vin capture_start misaligned buf" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    const bad: ?*anyopaque = @ptrFromInt(vin_util.k_ra8_vin_test_fb_alt + 1);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal_vin.ra8_vin_capture_start(bad, k_ra8_vin_test_w, k_ra8_vin_test_h, hal_vin.k_ra8_vin_input_rgb888),
    );
}

test "vin capture_stop wrapper" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    const buf: ?*anyopaque = @ptrFromInt(vin_util.k_ra8_vin_test_fb_alt);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_vin.ra8_vin_capture_start(buf, k_ra8_vin_test_w, k_ra8_vin_test_h, hal_vin.k_ra8_vin_input_rgb888),
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_capture_stop());
    const mc = c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*;
    try std.testing.expectEqual(@as(u32, 0), mc & c.k_ra8_vin_mc_me);
}

test "vin set_window happy" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_vin.ra8_vin_set_window(
            k_ra8_vin_test_window_x,
            k_ra8_vin_test_window_y,
            k_ra8_vin_test_window_w,
            k_ra8_vin_test_window_h,
        ),
    );
    try std.testing.expectEqual(@as(u32, k_ra8_vin_test_window_y), c.ra8_vin_reg32(c.k_ra8_vin_off_slprc).*);
    try std.testing.expectEqual(@as(u32, k_ra8_vin_test_window_x), c.ra8_vin_reg32(c.k_ra8_vin_off_spprc).*);
}

test "vin set_window invalid" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_window(0, 0, 0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_vin.ra8_vin_set_window(4090, 0, 100, 1));
}

test "vin attach_frame_handler" {
    prep();
    s_vin_frame_count = 0;
    s_vin_frame_last_buf = null;
    s_vin_frame_last_len = 0;
    s_vin_frame_last_ctx = null;

    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));

    const buf: ?*anyopaque = @ptrFromInt(vin_util.k_ra8_vin_test_fb_alt);
    const ctx_ptr: ?*anyopaque = @ptrFromInt(vin_util.k_ra8_vin_test_ctx);
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_attach_frame_handler(stubVinFrame, ctx_ptr));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_vin.ra8_vin_capture_start(buf, k_ra8_vin_test_w, k_ra8_vin_test_h, hal_vin.k_ra8_vin_input_raw8),
    );

    c.ra8_vin_reg32(c.k_ra8_vin_off_ints).* = c.k_ra8_vin_int_fme;
    hal_vin.ra8_vin_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_vin_frame_count);
    try std.testing.expectEqual(@intFromPtr(buf), @intFromPtr(s_vin_frame_last_buf));
    try std.testing.expectEqual(
        @as(u32, k_ra8_vin_test_w) * @as(u32, k_ra8_vin_test_h),
        s_vin_frame_last_len,
    );
    try std.testing.expectEqual(@as(usize, vin_util.k_ra8_vin_test_ctx), @intFromPtr(s_vin_frame_last_ctx));

    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_attach_frame_handler(null, null));
    c.ra8_vin_reg32(c.k_ra8_vin_off_ints).* = c.k_ra8_vin_int_fme;
    hal_vin.ra8_vin_dispatch();
    try std.testing.expectEqual(@as(u32, 1), s_vin_frame_count);
}

test "vin deinit" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal_vin.ra8_vin_deinit());

    try std.testing.expectEqual(@as(u32, 0), c.ra8_vin_reg32(c.k_ra8_vin_off_mc).*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_vin_reg32(c.k_ra8_vin_off_fc).*);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_vin_reg32(c.k_ra8_vin_off_ie).*);
}
