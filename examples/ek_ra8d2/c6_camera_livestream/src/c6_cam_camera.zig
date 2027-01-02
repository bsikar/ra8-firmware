//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Camera initialization and VGA UYVY to QVGA JPEG frame production.
//! The CEU keeps the bench-proven 640x480 packed UYVY configuration. Each
//! browser request captures a complete frame, downsamples by two in both axes
//! while converting BT.601 YCbCr to RGB888, then uses the repository's
//! baseline software JPEG encoder. CEU, RGB, and JPEG buffers live in SDRAM.

const core = @import("fw_core");
const board = @import("ra8_board");
const ext_ic = @import("ra8_ext_ic");
const ov5640 = @import("fw_ov5640");
const camera = @import("fw_camera");
const cam = @import("example_helpers").c6_cam_types;

const ok: u16 = 0;
const null_ptr: u16 = 0x504;

const ra8_ov5640_mode_vga_uyvy: u8 = 0;
const ra8_camera_format_uyvy422: u8 = 1;

const ra8_ceu_fmt_data_synchronous: u8 = 1;
const ra8_ceu_capture_single: u8 = 0;
const ra8_ceu_bus_8_bit: u8 = 0;
const ra8_ceu_pol_high_active: u8 = 0;
const ra8_ceu_edge_rising: u8 = 0;
const ra8_ceu_input_cb0_y0_cr0_y1: u8 = 0;
const ra8_ceu_output_ycbcr_422: u8 = 1;
const ra8_ceu_burst_32: u8 = 0;
const ra8_ceu_field_immediate: u8 = 0;

const sw_cam_source_width: u16 = 640;
const sw_cam_source_height: u16 = 480;
const sw_cam_source_stride: u32 = @as(u32, sw_cam_source_width) * 2;
const sw_cam_source_bytes: u32 = sw_cam_source_stride * sw_cam_source_height;
const sw_cam_stream_width: u16 = 320;
const sw_cam_stream_height: u16 = 240;
const sw_cam_rgb_bytes: u32 = @as(u32, sw_cam_stream_width) * sw_cam_stream_height * 3;
const sw_cam_jpeg_bytes: u32 = sw_cam_rgb_bytes;
const sw_cam_jpeg_quality: u8 = 65;
const sw_cam_xclk_hz: u32 = 24_000_000;
const sw_cam_mode_settle_ms: u32 = 100;
const sw_cam_poll_ms: u32 = 5;
const sw_cam_poll_attempts: u32 = 800;

const C6CamFrameTiming = @import("c6_camera_server").net.C6CamFrameTiming;
const Ra8I2cBusOps = cam.Ra8I2cBusOps;
const Ra8Ov5640 = cam.Ra8Ov5640;
const Ra8Ov5640I2cCtx = cam.Ra8Ov5640I2cCtx;
const Ra8CameraBuffer = cam.Ra8CameraBuffer;
const Ra8CameraFrame = cam.Ra8CameraFrame;
const Ra8CameraSource = cam.Ra8CameraSource;
const Ra8CameraCodec = cam.Ra8CameraCodec;
const Ra8CameraSourceCeuCfg = cam.Ra8CameraSourceCeuCfg;
const Ra8CameraSourceCeuState = cam.Ra8CameraSourceCeuState;

const Ra8CameraCodecJpegSwCfg = extern struct {
    rgb_workspace: ?[*]u8 = null,
    rgb_workspace_capacity: u32 = 0,
    output_width: u16 = 0,
    output_height: u16 = 0,
    quality: u8 = 0,
};

const Ra8CameraCodecJpegSwState = extern struct {
    cfg: Ra8CameraCodecJpegSwCfg = .{},
};

const cameraDelayMs = cam.cameraDelayMs;
const fw_camera_source_ceu_get_last_events = cam.fw_camera_source_ceu_get_last_events;
const c6_cam_puts = cam.c6_cam_puts;
const c6_cam_put_u32 = cam.c6_cam_put_u32;

var capture: [sw_cam_source_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var rgb: [sw_cam_rgb_bytes]u8 align(8) linksection(".sdram_data") = undefined;
var jpeg: [sw_cam_jpeg_bytes]u8 align(8) linksection(".sdram_data") = undefined;

var camera_sensor: Ra8Ov5640 = .{};
var c6_cam_sensor_i2c: Ra8Ov5640I2cCtx = .{};
var source: Ra8CameraSource = .{};
var source_state: Ra8CameraSourceCeuState = .{};
var codec: Ra8CameraCodec = .{};
var codec_state: Ra8CameraCodecJpegSwState = .{};

fn bindSensor() u16 {
    var ops: Ra8I2cBusOps = .{};
    const ops_err = board.camera.i2cOps(&ops);
    if (ops_err != ok) return ops_err;
    return ov5640.bindI2c(@ptrCast(&camera_sensor), @ptrCast(&c6_cam_sensor_i2c), @ptrCast(&ops), cameraDelayMs);
}

fn sourceConfig() Ra8CameraSourceCeuCfg {
    return .{
        .ceu = .{
            .width_px = sw_cam_source_width,
            .height_px = sw_cam_source_height,
            .x_capture_px = @intCast(sw_cam_source_stride),
            .y_capture_lines = sw_cam_source_height,
            .dst_stride = @intCast(sw_cam_source_stride),
            .bytes_per_pixel = 2,
            .capture_format = ra8_ceu_fmt_data_synchronous,
            .capture_mode = ra8_ceu_capture_single,
            .data_bus = ra8_ceu_bus_8_bit,
            .hsync_polarity = ra8_ceu_pol_high_active,
            .vsync_polarity = ra8_ceu_pol_high_active,
            .field_polarity = ra8_ceu_pol_high_active,
            .input_order = ra8_ceu_input_cb0_y0_cr0_y1,
            .output_format = ra8_ceu_output_ycbcr_422,
            .burst_mode = ra8_ceu_burst_32,
            .first_field = ra8_ceu_field_immediate,
            .edge = .{
                .data = ra8_ceu_edge_rising,
                .hsync = ra8_ceu_edge_rising,
                .vsync = ra8_ceu_edge_rising,
                .field = ra8_ceu_edge_rising,
            },
            .byte_swap = .{
                .swap_8_bit = false,
                .swap_16_bit = true,
                .swap_32_bit = true,
            },
            .scale = .{
                .h_output_clip = sw_cam_source_width,
                .v_output_clip = sw_cam_source_height,
            },
        },
        .output = .{
            .frame_bytes_max = sw_cam_source_bytes,
            .stride_bytes = sw_cam_source_stride,
            .width = sw_cam_source_width,
            .height = sw_cam_source_height,
            .format = ra8_camera_format_uyvy422,
        },
        .poll_interval_ms = sw_cam_poll_ms,
        .poll_attempts = sw_cam_poll_attempts,
    };
}

pub fn c6_cam_camera_init() u16 {
    var err = board.camera.xclkStart(sw_cam_xclk_hz);
    if (err != ok) return err;
    err = board.camera.selectParallel();
    if (err != ok) return err;
    core.time.delayMs(sw_cam_mode_settle_ms);
    err = board.camera.reset();
    if (err != ok) return err;
    err = bindSensor();
    if (err != ok) return err;

    const source_cfg = sourceConfig();
    err = ext_ic.abi.fw_camera_ov5640_open(&source, &source_state, &camera_sensor, ra8_ov5640_mode_vga_uyvy, &source_cfg);
    if (err != ok) return err;
    err = board.camera.routeParallelPins();
    if (err != ok) return err;

    const codec_cfg = Ra8CameraCodecJpegSwCfg{
        .rgb_workspace = &rgb,
        .rgb_workspace_capacity = rgb.len,
        .output_width = sw_cam_stream_width,
        .output_height = sw_cam_stream_height,
        .quality = sw_cam_jpeg_quality,
    };
    return camera.fw_camera_codec_jpeg_sw_init(@ptrCast(&codec), @ptrCast(&codec_state), @ptrCast(&codec_cfg));
}

pub fn c6_cam_camera_capture_jpeg(
    out_jpeg: ?*?*const u8,
    out_bytes: ?*u32,
    out_timing: ?*C6CamFrameTiming,
) u16 {
    const out_ptr = out_jpeg orelse return null_ptr;
    const out_len = out_bytes orelse return null_ptr;
    const timing = out_timing orelse return null_ptr;

    out_ptr.* = null;
    out_len.* = 0;
    timing.* = .{};

    const capture_start = core.time.ms();
    timing.timestamp_ms = capture_start;

    const capture_buffer = Ra8CameraBuffer{
        .data = &capture,
        .capacity = capture.len,
    };
    var captured: Ra8CameraFrame = .{};
    var err = camera.fw_camera_source_capture(@ptrCast(&source), @ptrCast(&capture_buffer), @ptrCast(&captured));
    const capture_end = core.time.ms();
    timing.capture_ms = capture_end -% capture_start;
    if (err != ok) return err;

    const encoded_buffer = Ra8CameraBuffer{
        .data = &jpeg,
        .capacity = jpeg.len,
    };
    var encoded: Ra8CameraFrame = .{};
    err = camera.fw_camera_codec_encode(@ptrCast(&codec), @ptrCast(&captured), @ptrCast(&encoded_buffer), @ptrCast(&encoded));
    timing.encode_ms = core.time.ms() -% capture_end;
    if (err != ok) return err;

    out_ptr.* = @ptrCast(encoded.data);
    out_len.* = encoded.bytes;
    return ok;
}

pub fn c6_cam_camera_description() [*:0]const u8 {
    return "frame=640x480 UYVY software-codec=320x240 JPEG";
}

pub fn c6_cam_camera_report_last_error() void {
    var events: u32 = 0;
    if (fw_camera_source_ceu_get_last_events(&source_state, &events) == ok) {
        c6_cam_puts(" ceu_events=");
        c6_cam_put_u32(events);
    }
}

pub const camera_ops: @import("c6_camera_server").CameraOps = .{
    .init = c6_cam_camera_init,
    .capture_jpeg = c6_cam_camera_capture_jpeg,
    .description = c6_cam_camera_description,
    .report_last_error = c6_cam_camera_report_last_error,
};
