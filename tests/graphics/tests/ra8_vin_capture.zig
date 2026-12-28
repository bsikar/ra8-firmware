// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_vin_capture`.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const vin_regs = @import("ra8_regs").vin;
const mocks = @import("ra8_test_mocks");
const vin_util = @import("vin_test_util.zig");
const fw_err = fw_core.err;

const ra8_vin_test_w: u16 = 640;
const ra8_vin_test_h: u16 = 480;
const ra8_vin_test_window_x: u16 = 16;
const ra8_vin_test_window_y: u16 = 8;
const ra8_vin_test_window_w: u16 = 320;
const ra8_vin_test_window_h: u16 = 240;

var vin_frame_count: u32 = 0;
var vin_frame_last_buf: ?*anyopaque = null;
var vin_frame_last_len: u32 = 0;
var vin_frame_last_ctx: ?*anyopaque = null;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn stubVinFrame(ctx: ?*anyopaque, buf: ?*anyopaque, len: u32) callconv(.c) void {
    vin_frame_count += 1;
    vin_frame_last_buf = buf;
    vin_frame_last_len = len;
    vin_frame_last_ctx = ctx;
}

test "vin init happy" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));

    const mc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mc).*;
    try std.testing.expectEqual(@as(u32, 0), mc & vin_regs.ra8_vin_mc_me);
    try std.testing.expect((mc & vin_regs.ra8_vin_mc_bps) != 0);
    try std.testing.expectEqual(@as(u32, vin_util.ra8_vin_input_rgb888) << 16, mc & vin_regs.ra8_vin_mc_inf);
    try std.testing.expectEqual(@as(u32, vin_regs.ra8_vin_im_odd_even) << 3, mc & vin_regs.ra8_vin_mc_im);

    try std.testing.expectEqual(@as(u32, vin_util.ra8_vin_test_stride), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_is).*);
    try std.testing.expectEqual(vin_util.ra8_vin_test_fb1, vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mb1).*);
    try std.testing.expectEqual(vin_util.ra8_vin_test_fb2, vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mb2).*);
    try std.testing.expectEqual(vin_util.ra8_vin_test_fb3, vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mb3).*);
    try std.testing.expectEqual(@as(u32, vin_util.ra8_vin_test_ie_mask), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_ie).*);
    try std.testing.expectEqual(@as(u32, vin_util.ra8_vin_test_si_val), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_si).*);
}

test "vin init null cfg" {
    prep();
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_vin_init(null));
}

test "vin init zero stride" {
    prep();
    var cfg = vin_util.makeCfg();
    cfg.image_stride_px = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_vin_init(&cfg));
}

test "vin init bad interlace mode" {
    prep();
    var cfg = vin_util.makeCfg();
    cfg.interlace_mode = 3;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_vin_init(&cfg));
}

test "vin init bad clp mode" {
    prep();
    var cfg = vin_util.makeCfg();
    cfg.pixel_clip_mode = 4;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_vin_init(&cfg));
}

test "vin reset" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_reset());
    const mc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mc).*;
    try std.testing.expectEqual(@as(u32, 0), mc & vin_regs.ra8_vin_mc_me);
}

test "vin capture_arm single" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_capture_arm(vin_util.ra8_vin_capture_single));

    const mc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mc).*;
    const fc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_fc).*;
    try std.testing.expect((mc & vin_regs.ra8_vin_mc_me) != 0);
    try std.testing.expectEqual(@as(u32, 0), fc & vin_regs.ra8_vin_fc_cc);
}

test "vin capture_arm continuous" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_capture_arm(vin_util.ra8_vin_capture_continuous));

    const mc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mc).*;
    const fc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_fc).*;
    try std.testing.expect((mc & vin_regs.ra8_vin_mc_me) != 0);
    try std.testing.expect((fc & vin_regs.ra8_vin_fc_cc) != 0);
}

test "vin capture_arm field-skip" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_vin_capture_arm(vin_util.ra8_vin_capture_continuous_field_skip),
    );
    const fc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_fc).*;
    try std.testing.expect((fc & vin_regs.ra8_vin_fc_cc) != 0);
}

test "vin capture_arm invalid mode" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_vin_capture_arm(0xFF));
}

test "vin capture_arm already running" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_capture_arm(vin_util.ra8_vin_capture_single));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_vin_capture_arm(vin_util.ra8_vin_capture_single));
}

test "vin capture_disarm" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_capture_arm(vin_util.ra8_vin_capture_continuous));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_capture_stop());

    const mc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mc).*;
    const fc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_fc).*;
    const mtcstop = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mtcstop).*;
    try std.testing.expectEqual(@as(u32, 0), mc & vin_regs.ra8_vin_mc_me);
    try std.testing.expectEqual(@as(u32, 0), fc & vin_regs.ra8_vin_fc_cc);
    try std.testing.expect((mtcstop & vin_regs.ra8_vin_mtcstop_req) != 0);
}

test "vin capture_disarm stuck AXI drain times out" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_capture_arm(vin_util.ra8_vin_capture_continuous));
    const mtc_reg = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mtcstop);
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(mtc_reg));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_vin_capture_stop());
    mocks.ra8_fake_mmio_reset();
}

test "vin capture_disarm idle" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_vin_capture_stop());
}

test "vin capture_start(buf,w,h,format) happy" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));

    const buf: ?*anyopaque = @ptrFromInt(vin_util.ra8_vin_test_fb_alt);
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_vin_capture_start(buf, ra8_vin_test_w, ra8_vin_test_h, vin_util.ra8_vin_input_rgb888),
    );
    try std.testing.expectEqual(vin_util.ra8_vin_test_fb_alt, vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mb1).*);
    try std.testing.expectEqual(@as(u32, ra8_vin_test_w), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_is).*);
    const mc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mc).*;
    try std.testing.expect((mc & vin_regs.ra8_vin_mc_me) != 0);
}

test "vin capture_start NULL buf" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(
        fw_err.null_ptr,
        hal.abi.ra8_vin_capture_start(null, ra8_vin_test_w, ra8_vin_test_h, vin_util.ra8_vin_input_rgb888),
    );
}

test "vin capture_start bad geometry" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    const buf: ?*anyopaque = @ptrFromInt(vin_util.ra8_vin_test_fb_alt);
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_vin_capture_start(buf, 0, ra8_vin_test_h, vin_util.ra8_vin_input_rgb888),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_vin_capture_start(buf, ra8_vin_test_w, 0, vin_util.ra8_vin_input_rgb888),
    );
}

test "vin capture_start misaligned buf" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    const bad: ?*anyopaque = @ptrFromInt(vin_util.ra8_vin_test_fb_alt + 1);
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_vin_capture_start(bad, ra8_vin_test_w, ra8_vin_test_h, vin_util.ra8_vin_input_rgb888),
    );
}

test "vin capture_stop wrapper" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    const buf: ?*anyopaque = @ptrFromInt(vin_util.ra8_vin_test_fb_alt);
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_vin_capture_start(buf, ra8_vin_test_w, ra8_vin_test_h, vin_util.ra8_vin_input_rgb888),
    );
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_capture_stop());
    const mc = vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mc).*;
    try std.testing.expectEqual(@as(u32, 0), mc & vin_regs.ra8_vin_mc_me);
}

test "vin set_window happy" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_vin_set_window(
            ra8_vin_test_window_x,
            ra8_vin_test_window_y,
            ra8_vin_test_window_w,
            ra8_vin_test_window_h,
        ),
    );
    try std.testing.expectEqual(@as(u32, ra8_vin_test_window_y), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_slprc).*);
    try std.testing.expectEqual(@as(u32, ra8_vin_test_window_x), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_spprc).*);
}

test "vin set_window invalid" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_vin_set_window(0, 0, 0, 0));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_vin_set_window(4090, 0, 100, 1));
}

test "vin attach_frame_handler" {
    prep();
    vin_frame_count = 0;
    vin_frame_last_buf = null;
    vin_frame_last_len = 0;
    vin_frame_last_ctx = null;

    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));

    const buf: ?*anyopaque = @ptrFromInt(vin_util.ra8_vin_test_fb_alt);
    const ctx_ptr: ?*anyopaque = @ptrFromInt(vin_util.ra8_vin_test_ctx);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_attach_frame_handler(stubVinFrame, ctx_ptr));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_vin_capture_start(buf, ra8_vin_test_w, ra8_vin_test_h, vin_util.ra8_vin_input_raw8),
    );

    vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_ints).* = vin_regs.ra8_vin_int_fme;
    hal.abi.ra8_vin_dispatch();
    try std.testing.expectEqual(@as(u32, 1), vin_frame_count);
    try std.testing.expectEqual(@intFromPtr(buf), @intFromPtr(vin_frame_last_buf));
    try std.testing.expectEqual(
        @as(u32, ra8_vin_test_w) * @as(u32, ra8_vin_test_h),
        vin_frame_last_len,
    );
    try std.testing.expectEqual(@as(usize, vin_util.ra8_vin_test_ctx), @intFromPtr(vin_frame_last_ctx));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_attach_frame_handler(null, null));
    vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_ints).* = vin_regs.ra8_vin_int_fme;
    hal.abi.ra8_vin_dispatch();
    try std.testing.expectEqual(@as(u32, 1), vin_frame_count);
}

test "vin deinit" {
    prep();
    const cfg = vin_util.makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_vin_deinit());

    try std.testing.expectEqual(@as(u32, 0), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_mc).*);
    try std.testing.expectEqual(@as(u32, 0), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_fc).*);
    try std.testing.expectEqual(@as(u32, 0), vin_regs.ra8_vin_reg32(vin_regs.ra8_vin_off_ie).*);
}
