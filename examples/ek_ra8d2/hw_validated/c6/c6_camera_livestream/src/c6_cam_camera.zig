//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Camera initialization and VGA UYVY to QVGA JPEG frame production.
//! The CEU keeps the bench-proven 640x480 packed UYVY configuration. Each
//! browser request captures a complete frame, downsamples by two in both axes
//! while converting BT.601 YCbCr to RGB888, then uses the repository's
//! baseline software JPEG encoder. CEU, RGB, and JPEG buffers live in SDRAM.

const k_ra8_ok: u16 = 0;
const k_ra8_err_null_ptr: u16 = 0x504;

const k_ra8_ov5640_mode_vga_uyvy: u8 = 0;
const k_ra8_camera_format_uyvy422: u8 = 1;

const k_ra8_ceu_fmt_data_synchronous: u8 = 1;
const k_ra8_ceu_capture_single: u8 = 0;
const k_ra8_ceu_bus_8_bit: u8 = 0;
const k_ra8_ceu_pol_high_active: u8 = 0;
const k_ra8_ceu_edge_rising: u8 = 0;
const k_ra8_ceu_input_cb0_y0_cr0_y1: u8 = 0;
const k_ra8_ceu_output_ycbcr_422: u8 = 1;
const k_ra8_ceu_burst_32: u8 = 0;
const k_ra8_ceu_field_immediate: u8 = 0;

const k_sw_cam_source_width: u16 = 640;
const k_sw_cam_source_height: u16 = 480;
const k_sw_cam_source_stride: u32 = @as(u32, k_sw_cam_source_width) * 2;
const k_sw_cam_source_bytes: u32 = k_sw_cam_source_stride * k_sw_cam_source_height;
const k_sw_cam_stream_width: u16 = 320;
const k_sw_cam_stream_height: u16 = 240;
const k_sw_cam_rgb_bytes: u32 = @as(u32, k_sw_cam_stream_width) * k_sw_cam_stream_height * 3;
const k_sw_cam_jpeg_bytes: u32 = k_sw_cam_rgb_bytes;
const k_sw_cam_jpeg_quality: u8 = 65;
const k_sw_cam_xclk_hz: u32 = 24_000_000;
const k_sw_cam_mode_settle_ms: u32 = 100;
const k_sw_cam_poll_ms: u32 = 5;
const k_sw_cam_poll_attempts: u32 = 800;

const C6CamFrameTiming = extern struct {
    timestamp_ms: u32 = 0,
    capture_ms: u32 = 0,
    convert_ms: u32 = 0,
    encode_ms: u32 = 0,
};

const DelayFn = *const fn (?*anyopaque, u32) callconv(.c) void;

const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) u16 = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) u16 = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,
};

const Ra8Ov5640Bus = extern struct {
    read_reg: ?*const anyopaque = null,
    write_reg: ?*const anyopaque = null,
    delay_ms: ?DelayFn = null,
    ctx: ?*anyopaque = null,
};

const Ra8Ov5640 = extern struct {
    bus: Ra8Ov5640Bus = .{},
    address: u8 = 0,
    initialized: bool = false,
};

const Ra8Ov5640I2cCtx = extern struct {
    bus: Ra8I2cBusOps = .{},
};

const Ra8CeuEdgeInfo = extern struct {
    data: u8 = 0,
    hsync: u8 = 0,
    vsync: u8 = 0,
    field: u8 = 0,
};

const Ra8CeuByteSwap = extern struct {
    swap_8_bit: bool = false,
    swap_16_bit: bool = false,
    swap_32_bit: bool = false,
};

const Ra8CeuScale = extern struct {
    h_mantissa: u16 = 0,
    h_fraction: u16 = 0,
    v_mantissa: u16 = 0,
    v_fraction: u16 = 0,
    h_output_clip: u16 = 0,
    v_output_clip: u16 = 0,
};

const Ra8CeuConfig = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    x_start_px: u16 = 0,
    y_start_px: u16 = 0,
    x_capture_px: u16 = 0,
    y_capture_lines: u16 = 0,
    dst_stride: u16 = 0,
    frame_drop: u8 = 0,
    bytes_per_pixel: u8 = 0,
    interrupts: u32 = 0,
    capture_format: u8 = 0,
    capture_mode: u8 = 0,
    data_bus: u8 = 0,
    hsync_polarity: u8 = 0,
    vsync_polarity: u8 = 0,
    field_polarity: u8 = 0,
    input_order: u8 = 0,
    output_format: u8 = 0,
    burst_mode: u8 = 0,
    first_field: u8 = 0,
    edge: Ra8CeuEdgeInfo = .{},
    byte_swap: Ra8CeuByteSwap = .{},
    scale: Ra8CeuScale = .{},
    interlace: bool = false,
    one_field_only: bool = false,
    bundle_write: bool = false,
    low_pass_filter: bool = false,
    image_area_size: u32 = 0,
};

const Ra8CameraBuffer = extern struct {
    data: ?[*]u8 = null,
    capacity: u32 = 0,
};

const Ra8CameraFrame = extern struct {
    data: ?[*]const u8 = null,
    bytes: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

const Ra8CameraInfo = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

const Ra8CameraSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8CameraCodec = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8CameraSourceCeuCfg = extern struct {
    ceu: Ra8CeuConfig = .{},
    output: Ra8CameraInfo = .{},
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
};

const Ra8CameraSourceCeuState = extern struct {
    info: Ra8CameraInfo = .{},
    capture_format: u8 = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    last_events: u32 = 0,
    initialized: bool = false,
};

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

inline fn ra8_board_camera_i2c_ops(out: *Ra8I2cBusOps) u16 {
    const Abi = struct {
        extern fn ra8_board_camera_i2c_ops(out: *Ra8I2cBusOps) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_i2c_ops(out));
}
extern fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, milliseconds: u32) callconv(.c) void;
inline fn ra8_board_camera_xclk_start(frequency_hz: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_camera_xclk_start(frequency_hz: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_xclk_start(frequency_hz));
}
inline fn ra8_board_camera_select_parallel() u16 {
    const Abi = struct {
        extern fn ra8_board_camera_select_parallel() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_select_parallel());
}
inline fn ra8_board_camera_reset() u16 {
    const Abi = struct {
        extern fn ra8_board_camera_reset() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_reset());
}
inline fn ra8_board_camera_route_parallel_pins() u16 {
    const Abi = struct {
        extern fn ra8_board_camera_route_parallel_pins() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_camera_route_parallel_pins());
}
extern fn fw_ov5640_bind_i2c(dev: *Ra8Ov5640, ctx: *Ra8Ov5640I2cCtx, ops: *const Ra8I2cBusOps, delay_ms: ?DelayFn) callconv(.c) u16;
extern fn fw_camera_ov5640_open(source: *Ra8CameraSource, state: *Ra8CameraSourceCeuState, sensor: *Ra8Ov5640, mode: u8, cfg: *const Ra8CameraSourceCeuCfg) callconv(.c) u16;
extern fn fw_camera_source_capture(source: *Ra8CameraSource, buffer: *const Ra8CameraBuffer, out_frame: *Ra8CameraFrame) callconv(.c) u16;
extern fn fw_camera_source_ceu_get_last_events(state: *const Ra8CameraSourceCeuState, out_events: *u32) callconv(.c) u16;
extern fn fw_camera_codec_jpeg_sw_init(codec: *Ra8CameraCodec, state: *Ra8CameraCodecJpegSwState, cfg: *const Ra8CameraCodecJpegSwCfg) callconv(.c) u16;
extern fn fw_camera_codec_encode(codec: *Ra8CameraCodec, input: *const Ra8CameraFrame, output: *const Ra8CameraBuffer, out_frame: *Ra8CameraFrame) callconv(.c) u16;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_time_ms() callconv(.c) u32;
extern fn c6_cam_puts(text: [*:0]const u8) callconv(.c) void;
extern fn c6_cam_put_u32(value: u32) callconv(.c) void;

var s_capture: [k_sw_cam_source_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var s_rgb: [k_sw_cam_rgb_bytes]u8 align(8) linksection(".sdram_data") = undefined;
var s_jpeg: [k_sw_cam_jpeg_bytes]u8 align(8) linksection(".sdram_data") = undefined;

var s_camera_sensor: Ra8Ov5640 = .{};
var s_c6_cam_sensor_i2c: Ra8Ov5640I2cCtx = .{};
var s_source: Ra8CameraSource = .{};
var s_source_state: Ra8CameraSourceCeuState = .{};
var s_codec: Ra8CameraCodec = .{};
var s_codec_state: Ra8CameraCodecJpegSwState = .{};

fn bindSensor() u16 {
    var ops: Ra8I2cBusOps = .{};
    const ops_err = ra8_board_camera_i2c_ops(&ops);
    if (ops_err != k_ra8_ok) return ops_err;
    return fw_ov5640_bind_i2c(&s_camera_sensor, &s_c6_cam_sensor_i2c, &ops, ra8_board_camera_delay_ms);
}

fn sourceConfig() Ra8CameraSourceCeuCfg {
    return .{
        .ceu = .{
            .width_px = k_sw_cam_source_width,
            .height_px = k_sw_cam_source_height,
            .x_capture_px = @intCast(k_sw_cam_source_stride),
            .y_capture_lines = k_sw_cam_source_height,
            .dst_stride = @intCast(k_sw_cam_source_stride),
            .bytes_per_pixel = 2,
            .capture_format = k_ra8_ceu_fmt_data_synchronous,
            .capture_mode = k_ra8_ceu_capture_single,
            .data_bus = k_ra8_ceu_bus_8_bit,
            .hsync_polarity = k_ra8_ceu_pol_high_active,
            .vsync_polarity = k_ra8_ceu_pol_high_active,
            .field_polarity = k_ra8_ceu_pol_high_active,
            .input_order = k_ra8_ceu_input_cb0_y0_cr0_y1,
            .output_format = k_ra8_ceu_output_ycbcr_422,
            .burst_mode = k_ra8_ceu_burst_32,
            .first_field = k_ra8_ceu_field_immediate,
            .edge = .{
                .data = k_ra8_ceu_edge_rising,
                .hsync = k_ra8_ceu_edge_rising,
                .vsync = k_ra8_ceu_edge_rising,
                .field = k_ra8_ceu_edge_rising,
            },
            .byte_swap = .{
                .swap_8_bit = false,
                .swap_16_bit = true,
                .swap_32_bit = true,
            },
            .scale = .{
                .h_output_clip = k_sw_cam_source_width,
                .v_output_clip = k_sw_cam_source_height,
            },
        },
        .output = .{
            .frame_bytes_max = k_sw_cam_source_bytes,
            .stride_bytes = k_sw_cam_source_stride,
            .width = k_sw_cam_source_width,
            .height = k_sw_cam_source_height,
            .format = k_ra8_camera_format_uyvy422,
        },
        .poll_interval_ms = k_sw_cam_poll_ms,
        .poll_attempts = k_sw_cam_poll_attempts,
    };
}

pub export fn c6_cam_camera_init() callconv(.c) u16 {
    var err = ra8_board_camera_xclk_start(k_sw_cam_xclk_hz);
    if (err != k_ra8_ok) return err;
    err = ra8_board_camera_select_parallel();
    if (err != k_ra8_ok) return err;
    ra8_delay_ms(k_sw_cam_mode_settle_ms);
    err = ra8_board_camera_reset();
    if (err != k_ra8_ok) return err;
    err = bindSensor();
    if (err != k_ra8_ok) return err;

    const source_cfg = sourceConfig();
    err = fw_camera_ov5640_open(&s_source, &s_source_state, &s_camera_sensor, k_ra8_ov5640_mode_vga_uyvy, &source_cfg);
    if (err != k_ra8_ok) return err;
    err = ra8_board_camera_route_parallel_pins();
    if (err != k_ra8_ok) return err;

    const codec_cfg = Ra8CameraCodecJpegSwCfg{
        .rgb_workspace = &s_rgb,
        .rgb_workspace_capacity = s_rgb.len,
        .output_width = k_sw_cam_stream_width,
        .output_height = k_sw_cam_stream_height,
        .quality = k_sw_cam_jpeg_quality,
    };
    return fw_camera_codec_jpeg_sw_init(&s_codec, &s_codec_state, &codec_cfg);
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

    const capture_start = ra8_time_ms();
    timing.timestamp_ms = capture_start;

    const capture_buffer = Ra8CameraBuffer{
        .data = &s_capture,
        .capacity = s_capture.len,
    };
    var captured: Ra8CameraFrame = .{};
    var err = fw_camera_source_capture(&s_source, &capture_buffer, &captured);
    const capture_end = ra8_time_ms();
    timing.capture_ms = capture_end -% capture_start;
    if (err != k_ra8_ok) return err;

    const encoded_buffer = Ra8CameraBuffer{
        .data = &s_jpeg,
        .capacity = s_jpeg.len,
    };
    var encoded: Ra8CameraFrame = .{};
    err = fw_camera_codec_encode(&s_codec, &captured, &encoded_buffer, &encoded);
    timing.encode_ms = ra8_time_ms() -% capture_end;
    if (err != k_ra8_ok) return err;

    out_ptr.* = encoded.data;
    out_len.* = encoded.bytes;
    return k_ra8_ok;
}

pub export fn c6_cam_camera_description() callconv(.c) [*:0]const u8 {
    return "frame=640x480 UYVY software-codec=320x240 JPEG";
}

pub export fn c6_cam_camera_report_last_error() callconv(.c) void {
    var events: u32 = 0;
    if (fw_camera_source_ceu_get_last_events(&s_source_state, &events) == k_ra8_ok) {
        c6_cam_puts(" ceu_events=");
        c6_cam_put_u32(events);
    }
}
