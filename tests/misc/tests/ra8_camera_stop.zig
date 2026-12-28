// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_camera_stop`.

const std = @import("std");
const c = @import("misc_part1_api");
const cam = @import("fw_camera");

const stop_width: u16 = 16;
const stop_height: u16 = 16;
const stop_stride: u32 = 32;
const stop_frame_bytes: u32 = 512;
const stop_poll_ms: u32 = 1;
const stop_poll_attempts: u32 = 3;

const TestStopCtx = struct {
    result: c.Ra8Err = 0,
    calls: u32 = 0,
};

fn testStopGetInfo(ctx: ?*anyopaque, out_info: ?*cam.Info) callconv(.c) c.Ra8Err {
    _ = ctx;
    out_info.?.* = .{
        .frame_bytes_max = stop_frame_bytes,
        .stride_bytes = stop_stride,
        .width = stop_width,
        .height = stop_height,
        .format = cam.core.format.uyvy422,
    };
    return c.k_ra8_ok;
}

fn testStopCapture(
    ctx: ?*anyopaque,
    buffer: ?*const cam.Buffer,
    out_frame: ?*cam.Frame,
) callconv(.c) c.Ra8Err {
    _ = ctx;
    _ = buffer;
    _ = out_frame;
    return c.k_ra8_err_not_supported;
}

fn testStopStop(ctx: ?*anyopaque) callconv(.c) c.Ra8Err {
    const fixture: *TestStopCtx = @ptrCast(@alignCast(ctx.?));
    fixture.calls += 1;
    return fixture.result;
}

const stop_iface: cam.SourceIface = .{
    .get_info = testStopGetInfo,
    .capture = testStopCapture,
    .stop = testStopStop,
};

const no_stop_iface: cam.SourceIface = .{
    .get_info = testStopGetInfo,
    .capture = testStopCapture,
    .stop = null,
};

fn testStopPrep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn testStopMakeCfg() c.FwCameraSourceCeuCfg {
    var ceu: c.Ra8CeuConfig = .{};
    ceu.width_px = stop_width;
    ceu.height_px = stop_height;
    ceu.x_capture_px = @intCast(stop_stride);
    ceu.y_capture_lines = stop_height;
    ceu.dst_stride = @intCast(stop_stride);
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
        .h_output_clip = stop_width,
        .v_output_clip = stop_height,
    };

    return .{
        .ceu = ceu,
        .output = .{
            .frame_bytes_max = stop_frame_bytes,
            .stride_bytes = stop_stride,
            .width = stop_width,
            .height = stop_height,
            .format = cam.core.format.uyvy422,
        },
        .poll_interval_ms = stop_poll_ms,
        .poll_attempts = stop_poll_attempts,
    };
}

test "camera stop: facade guards" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, cam.fw_camera_source_stop(null));

    var unbound: cam.Source = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, cam.fw_camera_source_stop(&unbound));

    var no_row_ctx: TestStopCtx = .{};
    var no_row: cam.Source = .{ .iface = &no_stop_iface, .ctx = &no_row_ctx };
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, cam.fw_camera_source_stop(&no_row));
    try std.testing.expectEqual(@as(u32, 0), no_row_ctx.calls);
    try std.testing.expect(no_row.iface != null);

    var refuse_ctx: TestStopCtx = .{ .result = c.k_ra8_err_hw_error, .calls = 0 };
    var refused: cam.Source = .{ .iface = &stop_iface, .ctx = &refuse_ctx };
    try std.testing.expectEqual(c.k_ra8_err_hw_error, cam.fw_camera_source_stop(&refused));
    try std.testing.expectEqual(@as(u32, 1), refuse_ctx.calls);
    try std.testing.expect(refused.iface != null);
    try std.testing.expectEqual(@as(?*anyopaque, &refuse_ctx), refused.ctx);

    var ok_ctx: TestStopCtx = .{};
    var released: cam.Source = .{ .iface = &stop_iface, .ctx = &ok_ctx };
    try std.testing.expectEqual(c.k_ra8_ok, cam.fw_camera_source_stop(&released));
    try std.testing.expectEqual(@as(u32, 1), ok_ctx.calls);
    try std.testing.expectEqual(@as(?*const cam.SourceIface, null), released.iface);
    try std.testing.expectEqual(@as(?*anyopaque, null), released.ctx);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, cam.fw_camera_source_stop(&released));
}

test "camera stop: fixed-frame backend" {
    var pixels: [stop_stride]u8 = @splat(0);
    const frame: cam.Frame = .{
        .data = &pixels,
        .bytes = pixels.len,
        .stride_bytes = pixels.len,
        .width = stop_width,
        .height = 1,
        .format = cam.core.format.uyvy422,
    };

    var source: cam.Source = .{};
    var state: cam.MemorySourceState = .{};
    try std.testing.expectEqual(c.k_ra8_ok, cam.fw_camera_source_memory_init(&source, &state, &frame));
    try std.testing.expectEqual(c.k_ra8_ok, cam.fw_camera_source_stop(&source));
    try std.testing.expectEqual(@as(?*const cam.SourceIface, null), source.iface);
    try std.testing.expectEqual(@as(?[*]const u8, null), state.frame.data);

    var info: cam.Info = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, cam.fw_camera_source_get_info(&source, &info));
}

test "camera stop: ceu backend releases the peripheral" {
    testStopPrep();
    var source: cam.Source = .{};
    var state: c.FwCameraSourceCeuState = .{};
    const cfg = testStopMakeCfg();

    try std.testing.expectEqual(c.k_ra8_ok, cam.fw_camera_source_ceu_init(&source, &state, &cfg));
    try std.testing.expect(state.initialized);

    var no_ctx = source;
    no_ctx.ctx = null;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, cam.fw_camera_source_stop(&no_ctx));

    state.initialized = false;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, cam.fw_camera_source_stop(&source));
    state.initialized = true;

    try std.testing.expectEqual(c.k_ra8_ok, cam.fw_camera_source_stop(&source));
    try std.testing.expectEqual(@as(?*const cam.SourceIface, null), source.iface);
    try std.testing.expectEqual(@as(?*anyopaque, null), source.ctx);
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(u32, 0), state.info.frame_bytes_max);

    var info: cam.Info = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, cam.fw_camera_source_get_info(&source, &info));

    try std.testing.expectEqual(c.k_ra8_ok, cam.fw_camera_source_ceu_init(&source, &state, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, cam.fw_camera_source_get_info(&source, &info));
    try std.testing.expectEqual(stop_frame_bytes, info.frame_bytes_max);
    try std.testing.expectEqual(c.k_ra8_ok, cam.fw_camera_source_stop(&source));
}
