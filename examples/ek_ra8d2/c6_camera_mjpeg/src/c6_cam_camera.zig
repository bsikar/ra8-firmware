//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OV5640 hardware-JPEG camera backend for the C6 MJPEG example.
//! Binds the reusable sensor and CEU source, captures one bounded JPEG, and
//! exposes it through the shared C6 camera-server contract.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const ov5640 = @import("fw_ov5640");
const camera = @import("fw_camera");
const cam = @import("example_helpers").c6_cam_types;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_size: u16 = 0x105;
const k_ra8_err_null_ptr: u16 = 0x504;

const k_ra8_ov5640_mode_vga_jpeg: u8 = 1;
const k_ra8_camera_format_jpeg: u8 = 2;

const k_ra8_ceu_fmt_data_enable: u8 = 2;
const k_ra8_ceu_capture_single: u8 = 0;
const k_ra8_ceu_bus_8_bit: u8 = 0;
const k_ra8_ceu_pol_high_active: u8 = 0;
const k_ra8_ceu_edge_rising: u8 = 0;
const k_ra8_ceu_input_cb0_y0_cr0_y1: u8 = 0;
const k_ra8_ceu_output_ycbcr_422: u8 = 1;
const k_ra8_ceu_burst_256: u8 = 3;
const k_ra8_ceu_field_immediate: u8 = 0;

const sensor_jpeg_buffer_bytes: u32 = 512 * 1024;
const sensor_jpeg_poll_ms: u32 = 2;
const sensor_jpeg_poll_tries: u32 = 2000;
const sensor_jpeg_xclk_hz: u32 = 24_000_000;
const sensor_jpeg_settle_ms: u32 = 100;
const sensor_jpeg_width: u16 = 640;
const sensor_jpeg_height: u16 = 480;

const jpeg_marker_prefix: u8 = 0xFF;
const jpeg_marker_soi: u8 = 0xD8;
const jpeg_marker_eoi: u8 = 0xD9;

const sccb_frame_reg_bytes: u32 = 2;
const sccb_frame_high_shift: u4 = 8;

const SccbOp = enum(u8) {
    none = 0,
    read = 1,
    write = 2,
};

const DiagnosticReg = struct {
    label: [:0]const u8,
    reg: u16,
};

const diag_regs = [_]DiagnosticReg{
    .{ .label = " r3000=", .reg = 0x3000 },
    .{ .label = " r3002=", .reg = 0x3002 },
    .{ .label = " r3006=", .reg = 0x3006 },
    .{ .label = " r3008=", .reg = 0x3008 },
    .{ .label = " r3034=", .reg = 0x3034 },
    .{ .label = " r3035=", .reg = 0x3035 },
    .{ .label = " r3036=", .reg = 0x3036 },
    .{ .label = " r3037=", .reg = 0x3037 },
    .{ .label = " r3103=", .reg = 0x3103 },
    .{ .label = " r3108=", .reg = 0x3108 },
    .{ .label = " r3824=", .reg = 0x3824 },
};

const C6CamFrameTiming = cam.C6CamFrameTiming;
const Ra8I2cBusOps = cam.Ra8I2cBusOps;
const Ra8Ov5640 = cam.Ra8Ov5640;
const Ra8Ov5640I2cCtx = cam.Ra8Ov5640I2cCtx;
const Ra8CameraBuffer = cam.Ra8CameraBuffer;
const Ra8CameraFrame = cam.Ra8CameraFrame;
const Ra8CameraSource = cam.Ra8CameraSource;
const Ra8CameraCodec = cam.Ra8CameraCodec;
const Ra8CameraSourceCeuCfg = cam.Ra8CameraSourceCeuCfg;
const Ra8CameraSourceCeuState = cam.Ra8CameraSourceCeuState;

const Ra8Ov5640JpegStatus = extern struct {
    encoded_bytes: u32 = 0,
    compression_width: u16 = 0,
    compression_height: u16 = 0,
    jpeg_ctrl01: u8 = 0,
    vfifo_ctrl00: u8 = 0,
    href_minimum_blanking: u8 = 0,
    fifo_overflow: bool = false,
    input_is_yuv422: bool = false,
    header_output: bool = false,
    compression_enabled: bool = false,
};

const cameraDelayMs = cam.cameraDelayMs;
const fw_camera_source_ceu_get_last_events = cam.fw_camera_source_ceu_get_last_events;
const c6_cam_puts = cam.c6_cam_puts;
const c6_cam_put_u32 = cam.c6_cam_put_u32;

var jpeg_val: [sensor_jpeg_buffer_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var sensor: Ra8Ov5640 = .{};
var sensor_i2c: Ra8Ov5640I2cCtx = .{};
var board_i2c: Ra8I2cBusOps = .{};
var source: Ra8CameraSource = .{};
var source_state: Ra8CameraSourceCeuState = .{};
var codec: Ra8CameraCodec = .{};
var last_jpeg_status: Ra8Ov5640JpegStatus = .{};
var last_jpeg_status_err: u16 = 0;
var last_sccb_err: u16 = 0;
var last_sccb_reg: u16 = 0;
var last_sccb_op: SccbOp = .none;
var camera_initialized: bool = false;
var sensor_bound: bool = false;
var sensor_streaming: bool = false;

fn decodeSccbReg(data: ?[*]const u8, len: u32) u16 {
    const bytes = data orelse return 0;
    if (len < sccb_frame_reg_bytes) return 0;
    const high: u16 = bytes[0];
    const low: u16 = bytes[1];
    return (high << sccb_frame_high_shift) | low;
}

fn tracedSccbWrite(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) u16 {
    const raw_ctx = ctx orelse return k_ra8_err_null_ptr;
    const seam: *const Ra8I2cBusOps = @ptrCast(@alignCast(raw_ctx));
    const write_fn = seam.write orelse return k_ra8_err_null_ptr;
    const err = write_fn(seam.ctx, addr, data, len, send_stop);
    last_sccb_op = .write;
    last_sccb_reg = decodeSccbReg(data, len);
    last_sccb_err = err;
    return err;
}

fn tracedSccbTransfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) u16 {
    const raw_ctx = ctx orelse return k_ra8_err_null_ptr;
    const seam: *const Ra8I2cBusOps = @ptrCast(@alignCast(raw_ctx));
    const xfer_fn = seam.transfer orelse return k_ra8_err_null_ptr;
    const err = xfer_fn(seam.ctx, addr, wr, wr_len, rd, rd_len);
    last_sccb_op = .read;
    last_sccb_reg = decodeSccbReg(wr, wr_len);
    last_sccb_err = err;
    return err;
}

fn sensorBind() u16 {
    const err = board.camera.i2cOps(&board_i2c);
    if (err != k_ra8_ok) return err;

    const traced = Ra8I2cBusOps{
        .write = tracedSccbWrite,
        .read = null,
        .transfer = tracedSccbTransfer,
        .ctx = &board_i2c,
    };
    return ov5640.bindI2c(@ptrCast(&sensor), @ptrCast(&sensor_i2c), @ptrCast(&traced), cameraDelayMs);
}

fn sensorCeuConfig() Ra8CameraSourceCeuCfg {
    return .{
        .ceu = .{
            .width_px = sensor_jpeg_width,
            .height_px = sensor_jpeg_height,
            .x_capture_px = sensor_jpeg_width,
            .y_capture_lines = sensor_jpeg_height,
            .dst_stride = sensor_jpeg_width,
            .bytes_per_pixel = 1,
            .capture_format = k_ra8_ceu_fmt_data_enable,
            .capture_mode = k_ra8_ceu_capture_single,
            .data_bus = k_ra8_ceu_bus_8_bit,
            .hsync_polarity = k_ra8_ceu_pol_high_active,
            .vsync_polarity = k_ra8_ceu_pol_high_active,
            .field_polarity = k_ra8_ceu_pol_high_active,
            .input_order = k_ra8_ceu_input_cb0_y0_cr0_y1,
            .output_format = k_ra8_ceu_output_ycbcr_422,
            .burst_mode = k_ra8_ceu_burst_256,
            .first_field = k_ra8_ceu_field_immediate,
            .edge = .{
                .data = k_ra8_ceu_edge_rising,
                .hsync = k_ra8_ceu_edge_rising,
                .vsync = k_ra8_ceu_edge_rising,
                .field = k_ra8_ceu_edge_rising,
            },
            .byte_swap = .{
                .swap_8_bit = true,
                .swap_16_bit = true,
                .swap_32_bit = true,
            },
            .image_area_size = sensor_jpeg_buffer_bytes,
        },
        .output = .{
            .frame_bytes_max = sensor_jpeg_buffer_bytes,
            .stride_bytes = 0,
            .width = sensor_jpeg_width,
            .height = sensor_jpeg_height,
            .format = k_ra8_camera_format_jpeg,
        },
        .poll_interval_ms = sensor_jpeg_poll_ms,
        .poll_attempts = sensor_jpeg_poll_tries,
    };
}

fn resetDiagnostics() void {
    camera_initialized = false;
    sensor_bound = false;
    last_sccb_op = .none;
    last_sccb_reg = 0;
    last_sccb_err = k_ra8_ok;
    sensor_streaming = false;
}

fn bringUpSensor() u16 {
    var err = board.camera.xclkStart(sensor_jpeg_xclk_hz);
    if (err == k_ra8_ok) err = board.camera.selectParallel();
    if (err == k_ra8_ok) {
        core.time.delayMs(sensor_jpeg_settle_ms);
        err = board.camera.reset();
    }
    if (err == k_ra8_ok) {
        err = sensorBind();
        if (err == k_ra8_ok) sensor_bound = true;
    }
    if (err == k_ra8_ok) {
        const cfg = sensorCeuConfig();
        err = hal.abi.fw_camera_ov5640_open(&source, &source_state, &sensor, k_ra8_ov5640_mode_vga_jpeg, &cfg);
        sensor_streaming = (err == k_ra8_ok);
    }
    return err;
}

fn bringUpPipeline() u16 {
    var err = board.camera.routeParallelPins();
    if (err == k_ra8_ok) err = camera.fw_camera_codec_passthrough_init(@ptrCast(&codec));
    return err;
}

pub export fn c6_cam_camera_init() callconv(.c) u16 {
    resetDiagnostics();
    var err = bringUpSensor();
    if (err == k_ra8_ok) err = bringUpPipeline();
    camera_initialized = (err == k_ra8_ok);
    return err;
}

fn jpegTrimToEoi(jpeg: [*]const u8, bytes: u32) u32 {
    if (bytes < 4 or jpeg[0] != jpeg_marker_prefix or jpeg[1] != jpeg_marker_soi) {
        return 0;
    }
    var i: u32 = 1;
    while (i < bytes) : (i += 1) {
        if (jpeg[i - 1] == jpeg_marker_prefix and jpeg[i] == jpeg_marker_eoi) {
            return i + 1;
        }
    }
    return 0;
}

pub export fn c6_cam_camera_capture_jpeg(
    out_jpeg: ?*?[*]const u8,
    out_bytes: ?*u32,
    out_timing: ?*C6CamFrameTiming,
) callconv(.c) u16 {
    const out_ptr = out_jpeg orelse return k_ra8_err_null_ptr;
    const out_len = out_bytes orelse return k_ra8_err_null_ptr;
    const timing = out_timing orelse return k_ra8_err_null_ptr;

    out_ptr.* = null;
    out_len.* = 0;
    timing.* = .{};

    const start = core.time.ms();
    timing.timestamp_ms = start;
    const buffer = Ra8CameraBuffer{
        .data = &jpeg_val,
        .capacity = jpeg_val.len,
    };

    if (!sensor_streaming) {
        const stream_err = ov5640.streamSet(@ptrCast(&sensor), 1);
        sensor_streaming = (stream_err == k_ra8_ok);
        if (stream_err != k_ra8_ok) return stream_err;
    }

    var frame: Ra8CameraFrame = .{};
    const err = camera.fw_camera_source_capture(@ptrCast(&source), @ptrCast(&buffer), @ptrCast(&frame));
    timing.capture_ms = core.time.ms() -% start;
    last_jpeg_status_err = ov5640.jpegStatusGet(@ptrCast(&sensor), @ptrCast(&last_jpeg_status));
    if (err != k_ra8_ok) return err;

    const frame_data = frame.data orelse return k_ra8_err_null_ptr;
    const jpeg_bytes = jpegTrimToEoi(frame_data, frame.bytes);
    if (jpeg_bytes == 0) return k_ra8_err_invalid_size;

    frame.bytes = jpeg_bytes;
    const no_output: Ra8CameraBuffer = .{};
    var jpeg: Ra8CameraFrame = .{};
    const codec_err = camera.fw_camera_codec_encode(@ptrCast(&codec), @ptrCast(&frame), @ptrCast(&no_output), @ptrCast(&jpeg));
    if (codec_err != k_ra8_ok) return codec_err;

    out_ptr.* = jpeg.data;
    out_len.* = jpeg.bytes;
    return k_ra8_ok;
}

pub export fn c6_cam_camera_description() callconv(.c) [*:0]const u8 {
    return "frame=640x480 sensor-JPEG CEU data-enable backend";
}

fn reportRegister(label: [:0]const u8, reg: u16) void {
    var value: u8 = 0;
    const err = ov5640.readReg(@ptrCast(&sensor), reg, &value);
    c6_cam_puts(label.ptr);
    if (err == k_ra8_ok) {
        c6_cam_put_u32(value);
    } else {
        c6_cam_puts(core.errToStr(err));
    }
}

fn reportSccbState() void {
    c6_cam_puts(" sccb_op=");
    c6_cam_puts(switch (last_sccb_op) {
        .read => "read",
        .write => "write",
        .none => "none",
    });
    c6_cam_puts(" sccb_reg=");
    c6_cam_put_u32(last_sccb_reg);
    c6_cam_puts(" sccb_err=");
    c6_cam_puts(core.errToStr(last_sccb_err));
}

fn reportSensorRegisters() void {
    if (!sensor_bound) return;
    for (diag_regs) |entry| {
        reportRegister(entry.label, entry.reg);
    }
}

fn reportCaptureEvents() void {
    var events: u32 = 0;
    if (fw_camera_source_ceu_get_last_events(&source_state, &events) == k_ra8_ok) {
        c6_cam_puts(" ceu_events=");
        c6_cam_put_u32(events);
    }
}

fn reportJpegStatusDetail() void {
    if (last_jpeg_status_err != k_ra8_ok) return;
    c6_cam_puts(" sensor_jpeg_bytes=");
    c6_cam_put_u32(last_jpeg_status.encoded_bytes);
    c6_cam_puts(" overflow=");
    c6_cam_put_u32(if (last_jpeg_status.fifo_overflow) 1 else 0);
    c6_cam_puts(" yuv422=");
    c6_cam_put_u32(if (last_jpeg_status.input_is_yuv422) 1 else 0);
    c6_cam_puts(" header=");
    c6_cam_put_u32(if (last_jpeg_status.header_output) 1 else 0);
    c6_cam_puts(" jpeg_enabled=");
    c6_cam_put_u32(if (last_jpeg_status.compression_enabled) 1 else 0);
    c6_cam_puts(" width=");
    c6_cam_put_u32(last_jpeg_status.compression_width);
    c6_cam_puts(" height=");
    c6_cam_put_u32(last_jpeg_status.compression_height);
    c6_cam_puts(" ctrl01=");
    c6_cam_put_u32(last_jpeg_status.jpeg_ctrl01);
    c6_cam_puts(" vfifo00=");
    c6_cam_put_u32(last_jpeg_status.vfifo_ctrl00);
    c6_cam_puts(" href_min=");
    c6_cam_put_u32(last_jpeg_status.href_minimum_blanking);
}

pub export fn c6_cam_camera_report_last_error() callconv(.c) void {
    reportSccbState();
    reportSensorRegisters();
    if (!camera_initialized) return;
    reportCaptureEvents();
    c6_cam_puts(" sensor_status=");
    c6_cam_puts(core.errToStr(last_jpeg_status_err));
    reportJpegStatusDetail();
}
