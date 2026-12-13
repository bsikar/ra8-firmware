// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_camera_stop.c`.

const std = @import("std");
const c = @import("c");

const k_stop_width: u16 = 16;
const k_stop_height: u16 = 16;
const k_stop_stride: u32 = 32;
const k_stop_frame_bytes: u32 = 512;
const k_stop_poll_ms: u32 = 1;
const k_stop_poll_attempts: u32 = 3;

const TestStopCtx = struct {
    result: c.ra8_err_t = 0,
    calls: u32 = 0,
};

fn testStopGetInfo(ctx: ?*anyopaque, out_info: [*c]c.ra8_camera_source_info_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    out_info.* = .{
        .frame_bytes_max = k_stop_frame_bytes,
        .stride_bytes = k_stop_stride,
        .width = k_stop_width,
        .height = k_stop_height,
        .format = c.k_ra8_camera_format_uyvy422,
    };
    return c.k_ra8_ok;
}

fn testStopCapture(
    ctx: ?*anyopaque,
    buffer: [*c]const c.ra8_camera_buffer_t,
    out_frame: [*c]c.ra8_camera_frame_t,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = buffer;
    _ = out_frame;
    return c.k_ra8_err_not_supported;
}

fn testStopStop(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const fixture: *TestStopCtx = @ptrCast(@alignCast(ctx.?));
    fixture.calls += 1;
    return fixture.result;
}

const s_stop_iface: c.ra8_camera_source_iface_t = .{
    .get_info = testStopGetInfo,
    .capture = testStopCapture,
    .stop = testStopStop,
};

const s_no_stop_iface: c.ra8_camera_source_iface_t = .{
    .get_info = testStopGetInfo,
    .capture = testStopCapture,
    .stop = null,
};

fn testStopPrep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn testStopMakeCfg() c.ra8_camera_source_ceu_cfg_t {
    var ceu = std.mem.zeroes(c.ra8_ceu_config_t);
    ceu.width_px = k_stop_width;
    ceu.height_px = k_stop_height;
    ceu.x_capture_px = @intCast(k_stop_stride);
    ceu.y_capture_lines = k_stop_height;
    ceu.dst_stride = @intCast(k_stop_stride);
    ceu.bytes_per_pixel = 2;
    ceu.capture_format = c.k_ra8_ceu_fmt_data_synchronous;
    ceu.capture_mode = c.k_ra8_ceu_capture_single;
    ceu.data_bus = c.k_ra8_ceu_bus_8_bit;
    ceu.hsync_polarity = c.k_ra8_ceu_pol_high_active;
    ceu.vsync_polarity = c.k_ra8_ceu_pol_high_active;
    ceu.field_polarity = c.k_ra8_ceu_pol_high_active;
    ceu.input_order = c.k_ra8_ceu_input_cb0_y0_cr0_y1;
    ceu.output_format = c.k_ra8_ceu_output_ycbcr_422;
    ceu.burst_mode = c.k_ra8_ceu_burst_32;
    ceu.first_field = c.k_ra8_ceu_field_immediate;
    ceu.edge = .{
        .data = c.k_ra8_ceu_edge_rising,
        .hsync = c.k_ra8_ceu_edge_rising,
        .vsync = c.k_ra8_ceu_edge_rising,
        .field = c.k_ra8_ceu_edge_rising,
    };
    ceu.byte_swap = .{
        .swap_8_bit = false,
        .swap_16_bit = true,
        .swap_32_bit = true,
    };
    ceu.scale = .{
        .h_mantissa = 0,
        .h_fraction = 0,
        .v_mantissa = 0,
        .v_fraction = 0,
        .h_output_clip = k_stop_width,
        .v_output_clip = k_stop_height,
    };

    return .{
        .ceu = ceu,
        .output = .{
            .frame_bytes_max = k_stop_frame_bytes,
            .stride_bytes = k_stop_stride,
            .width = k_stop_width,
            .height = k_stop_height,
            .format = c.k_ra8_camera_format_uyvy422,
        },
        .poll_interval_ms = k_stop_poll_ms,
        .poll_attempts = k_stop_poll_attempts,
    };
}

test "camera stop: facade guards" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_stop(null));

    var unbound = std.mem.zeroes(c.ra8_camera_source_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_stop(&unbound));

    var no_row_ctx: TestStopCtx = .{};
    var no_row: c.ra8_camera_source_t = .{ .iface = &s_no_stop_iface, .ctx = &no_row_ctx };
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_stop(&no_row));
    try std.testing.expectEqual(@as(u32, 0), no_row_ctx.calls);
    try std.testing.expect(no_row.iface != null);

    var refuse_ctx: TestStopCtx = .{ .result = c.k_ra8_err_hw_error, .calls = 0 };
    var refused: c.ra8_camera_source_t = .{ .iface = &s_stop_iface, .ctx = &refuse_ctx };
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_camera_source_stop(&refused));
    try std.testing.expectEqual(@as(u32, 1), refuse_ctx.calls);
    try std.testing.expect(refused.iface != null);
    try std.testing.expectEqual(@as(?*anyopaque, &refuse_ctx), refused.ctx);

    var ok_ctx: TestStopCtx = .{};
    var released: c.ra8_camera_source_t = .{ .iface = &s_stop_iface, .ctx = &ok_ctx };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_stop(&released));
    try std.testing.expectEqual(@as(u32, 1), ok_ctx.calls);
    try std.testing.expectEqual(@as([*c]const c.ra8_camera_source_iface_t, null), released.iface);
    try std.testing.expectEqual(@as(?*anyopaque, null), released.ctx);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_stop(&released));
}

test "camera stop: fixed-frame backend" {
    var pixels: [k_stop_stride]u8 = @splat(0);
    const frame: c.ra8_camera_frame_t = .{
        .data = &pixels,
        .bytes = pixels.len,
        .stride_bytes = pixels.len,
        .width = k_stop_width,
        .height = 1,
        .format = c.k_ra8_camera_format_uyvy422,
    };

    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var state = std.mem.zeroes(c.ra8_camera_source_memory_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_memory_init(&source, &state, &frame));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_stop(&source));
    try std.testing.expectEqual(@as([*c]const c.ra8_camera_source_iface_t, null), source.iface);
    try std.testing.expectEqual(@as([*c]const u8, null), state.frame.data);

    var info = std.mem.zeroes(c.ra8_camera_source_info_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_get_info(&source, &info));
}

test "camera stop: ceu backend releases the peripheral" {
    testStopPrep();
    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    const cfg = testStopMakeCfg();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_init(&source, &state, &cfg));
    try std.testing.expect(state.initialized);

    var no_ctx = source;
    no_ctx.ctx = null;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_stop(&no_ctx));

    state.initialized = false;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_stop(&source));
    state.initialized = true;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_stop(&source));
    try std.testing.expectEqual(@as([*c]const c.ra8_camera_source_iface_t, null), source.iface);
    try std.testing.expectEqual(@as(?*anyopaque, null), source.ctx);
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(u32, 0), state.info.frame_bytes_max);

    var info = std.mem.zeroes(c.ra8_camera_source_info_t);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_get_info(&source, &info));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_init(&source, &state, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_get_info(&source, &info));
    try std.testing.expectEqual(k_stop_frame_bytes, info.frame_bytes_max);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_stop(&source));
}
