//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! OV5640 hardware-JPEG camera backend for the C6 MJPEG example.
//! Binds the reusable sensor and CEU source, captures one bounded JPEG, and
//! exposes it through the shared C6 camera-server contract.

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

const k_sensor_jpeg_buffer_bytes: u32 = 512 * 1024;
const k_sensor_jpeg_poll_ms: u32 = 2;
const k_sensor_jpeg_poll_tries: u32 = 2000;
const k_sensor_jpeg_xclk_hz: u32 = 24_000_000;
const k_sensor_jpeg_settle_ms: u32 = 100;
const k_sensor_jpeg_width: u16 = 640;
const k_sensor_jpeg_height: u16 = 480;

const k_jpeg_marker_prefix: u8 = 0xFF;
const k_jpeg_marker_soi: u8 = 0xD8;
const k_jpeg_marker_eoi: u8 = 0xD9;

const k_sccb_frame_reg_bytes: u32 = 2;
const k_sccb_frame_high_shift: u4 = 8;

const SccbOp = enum(u8) {
    none = 0,
    read = 1,
    write = 2,
};

const DiagnosticReg = struct {
    label: [*:0]const u8,
    reg: u16,
};

const k_diag_regs = [_]DiagnosticReg{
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

const C6CamFrameTiming = extern struct {
    timestamp_ms: u32 = 0,
    capture_ms: u32 = 0,
    convert_ms: u32 = 0,
    encode_ms: u32 = 0,
};

const DelayFn = *const fn (?*anyopaque, u32) callconv(.c) void;
const WriteFn = *const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) u16;
const ReadFn = *const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) u16;
const TransferFn = *const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) u16;

const Ra8I2cBusOps = extern struct {
    write: ?WriteFn = null,
    read: ?ReadFn = null,
    transfer: ?TransferFn = null,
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
extern fn fw_ov5640_stream_set(dev: *Ra8Ov5640, enabled: u8) callconv(.c) u16;
extern fn fw_ov5640_jpeg_status_get(dev: *Ra8Ov5640, out_status: *Ra8Ov5640JpegStatus) callconv(.c) u16;
extern fn fw_ov5640_read_reg(dev: *Ra8Ov5640, reg: u16, out_value: *u8) callconv(.c) u16;
extern fn fw_camera_ov5640_open(source: *Ra8CameraSource, state: *Ra8CameraSourceCeuState, sensor: *Ra8Ov5640, mode: u8, cfg: *const Ra8CameraSourceCeuCfg) callconv(.c) u16;
extern fn fw_camera_source_capture(source: *Ra8CameraSource, buffer: *const Ra8CameraBuffer, out_frame: *Ra8CameraFrame) callconv(.c) u16;
extern fn fw_camera_source_ceu_get_last_events(state: *const Ra8CameraSourceCeuState, out_events: *u32) callconv(.c) u16;
extern fn fw_camera_codec_passthrough_init(codec: *Ra8CameraCodec) callconv(.c) u16;
extern fn fw_camera_codec_encode(codec: *Ra8CameraCodec, input: *const Ra8CameraFrame, output: *const Ra8CameraBuffer, out_frame: *Ra8CameraFrame) callconv(.c) u16;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_time_ms() callconv(.c) u32;
extern fn ra8_err_to_str(err: u16) callconv(.c) [*:0]const u8;
extern fn c6_cam_puts(text: [*:0]const u8) callconv(.c) void;
extern fn c6_cam_put_u32(value: u32) callconv(.c) void;

var s_jpeg: [k_sensor_jpeg_buffer_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var s_sensor: Ra8Ov5640 = .{};
var s_sensor_i2c: Ra8Ov5640I2cCtx = .{};
var s_board_i2c: Ra8I2cBusOps = .{};
var s_source: Ra8CameraSource = .{};
var s_source_state: Ra8CameraSourceCeuState = .{};
var s_codec: Ra8CameraCodec = .{};
var s_last_jpeg_status: Ra8Ov5640JpegStatus = .{};
var s_last_jpeg_status_err: u16 = 0;
var s_last_sccb_err: u16 = 0;
var s_last_sccb_reg: u16 = 0;
var s_last_sccb_op: SccbOp = .none;
var s_camera_initialized: bool = false;
var s_sensor_bound: bool = false;
var s_sensor_streaming: bool = false;

fn decodeSccbReg(data: ?[*]const u8, len: u32) u16 {
    const bytes = data orelse return 0;
    if (len < k_sccb_frame_reg_bytes) return 0;
    const high: u16 = bytes[0];
    const low: u16 = bytes[1];
    return (high << k_sccb_frame_high_shift) | low;
}

fn tracedSccbWrite(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) u16 {
    const seam: *const Ra8I2cBusOps = @ptrCast(@alignCast(ctx.?));
    const err = seam.write.?(seam.ctx, addr, data, len, send_stop);
    s_last_sccb_op = .write;
    s_last_sccb_reg = decodeSccbReg(data, len);
    s_last_sccb_err = err;
    return err;
}

fn tracedSccbTransfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) u16 {
    const seam: *const Ra8I2cBusOps = @ptrCast(@alignCast(ctx.?));
    const err = seam.transfer.?(seam.ctx, addr, wr, wr_len, rd, rd_len);
    s_last_sccb_op = .read;
    s_last_sccb_reg = decodeSccbReg(wr, wr_len);
    s_last_sccb_err = err;
    return err;
}

fn sensorBind() u16 {
    const err = ra8_board_camera_i2c_ops(&s_board_i2c);
    if (err != k_ra8_ok) return err;

    const traced = Ra8I2cBusOps{
        .write = tracedSccbWrite,
        .read = null,
        .transfer = tracedSccbTransfer,
        .ctx = &s_board_i2c,
    };
    return fw_ov5640_bind_i2c(&s_sensor, &s_sensor_i2c, &traced, ra8_board_camera_delay_ms);
}

fn sensorCeuConfig() Ra8CameraSourceCeuCfg {
    return .{
        .ceu = .{
            .width_px = k_sensor_jpeg_width,
            .height_px = k_sensor_jpeg_height,
            .x_capture_px = k_sensor_jpeg_width,
            .y_capture_lines = k_sensor_jpeg_height,
            .dst_stride = k_sensor_jpeg_width,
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
            .image_area_size = k_sensor_jpeg_buffer_bytes,
        },
        .output = .{
            .frame_bytes_max = k_sensor_jpeg_buffer_bytes,
            .stride_bytes = 0,
            .width = k_sensor_jpeg_width,
            .height = k_sensor_jpeg_height,
            .format = k_ra8_camera_format_jpeg,
        },
        .poll_interval_ms = k_sensor_jpeg_poll_ms,
        .poll_attempts = k_sensor_jpeg_poll_tries,
    };
}

fn resetDiagnostics() void {
    s_camera_initialized = false;
    s_sensor_bound = false;
    s_last_sccb_op = .none;
    s_last_sccb_reg = 0;
    s_last_sccb_err = k_ra8_ok;
    s_sensor_streaming = false;
}

fn bringUpSensor() u16 {
    var err = ra8_board_camera_xclk_start(k_sensor_jpeg_xclk_hz);
    if (err == k_ra8_ok) err = ra8_board_camera_select_parallel();
    if (err == k_ra8_ok) {
        ra8_delay_ms(k_sensor_jpeg_settle_ms);
        err = ra8_board_camera_reset();
    }
    if (err == k_ra8_ok) {
        err = sensorBind();
        if (err == k_ra8_ok) s_sensor_bound = true;
    }
    if (err == k_ra8_ok) {
        const cfg = sensorCeuConfig();
        err = fw_camera_ov5640_open(&s_source, &s_source_state, &s_sensor, k_ra8_ov5640_mode_vga_jpeg, &cfg);
        s_sensor_streaming = (err == k_ra8_ok);
    }
    return err;
}

fn bringUpPipeline() u16 {
    var err = ra8_board_camera_route_parallel_pins();
    if (err == k_ra8_ok) err = fw_camera_codec_passthrough_init(&s_codec);
    return err;
}

pub export fn c6_cam_camera_init() callconv(.c) u16 {
    resetDiagnostics();
    var err = bringUpSensor();
    if (err == k_ra8_ok) err = bringUpPipeline();
    s_camera_initialized = (err == k_ra8_ok);
    return err;
}

fn jpegTrimToEoi(jpeg: [*]const u8, bytes: u32) u32 {
    if (bytes < 4 or jpeg[0] != k_jpeg_marker_prefix or jpeg[1] != k_jpeg_marker_soi) {
        return 0;
    }
    var i: u32 = 1;
    while (i < bytes) : (i += 1) {
        if (jpeg[i - 1] == k_jpeg_marker_prefix and jpeg[i] == k_jpeg_marker_eoi) {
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

    const start = ra8_time_ms();
    timing.timestamp_ms = start;
    const buffer = Ra8CameraBuffer{
        .data = &s_jpeg,
        .capacity = s_jpeg.len,
    };

    if (!s_sensor_streaming) {
        const stream_err = fw_ov5640_stream_set(&s_sensor, 1);
        s_sensor_streaming = (stream_err == k_ra8_ok);
        if (stream_err != k_ra8_ok) return stream_err;
    }

    var frame: Ra8CameraFrame = .{};
    const err = fw_camera_source_capture(&s_source, &buffer, &frame);
    timing.capture_ms = ra8_time_ms() -% start;
    s_last_jpeg_status_err = fw_ov5640_jpeg_status_get(&s_sensor, &s_last_jpeg_status);
    if (err != k_ra8_ok) return err;

    const jpeg_bytes = jpegTrimToEoi(frame.data.?, frame.bytes);
    if (jpeg_bytes == 0) return k_ra8_err_invalid_size;

    frame.bytes = jpeg_bytes;
    const no_output: Ra8CameraBuffer = .{};
    var jpeg: Ra8CameraFrame = .{};
    const codec_err = fw_camera_codec_encode(&s_codec, &frame, &no_output, &jpeg);
    if (codec_err != k_ra8_ok) return codec_err;

    out_ptr.* = jpeg.data;
    out_len.* = jpeg.bytes;
    return k_ra8_ok;
}

pub export fn c6_cam_camera_description() callconv(.c) [*:0]const u8 {
    return "frame=640x480 sensor-JPEG CEU data-enable backend";
}

fn reportRegister(label: [*:0]const u8, reg: u16) void {
    var value: u8 = 0;
    const err = fw_ov5640_read_reg(&s_sensor, reg, &value);
    c6_cam_puts(label);
    if (err == k_ra8_ok) {
        c6_cam_put_u32(value);
    } else {
        c6_cam_puts(ra8_err_to_str(err));
    }
}

fn reportSccbState() void {
    c6_cam_puts(" sccb_op=");
    c6_cam_puts(switch (s_last_sccb_op) {
        .read => "read",
        .write => "write",
        .none => "none",
    });
    c6_cam_puts(" sccb_reg=");
    c6_cam_put_u32(s_last_sccb_reg);
    c6_cam_puts(" sccb_err=");
    c6_cam_puts(ra8_err_to_str(s_last_sccb_err));
}

fn reportSensorRegisters() void {
    if (!s_sensor_bound) return;
    for (k_diag_regs) |entry| {
        reportRegister(entry.label, entry.reg);
    }
}

fn reportCaptureEvents() void {
    var events: u32 = 0;
    if (fw_camera_source_ceu_get_last_events(&s_source_state, &events) == k_ra8_ok) {
        c6_cam_puts(" ceu_events=");
        c6_cam_put_u32(events);
    }
}

fn reportJpegStatusDetail() void {
    if (s_last_jpeg_status_err != k_ra8_ok) return;
    c6_cam_puts(" sensor_jpeg_bytes=");
    c6_cam_put_u32(s_last_jpeg_status.encoded_bytes);
    c6_cam_puts(" overflow=");
    c6_cam_put_u32(if (s_last_jpeg_status.fifo_overflow) 1 else 0);
    c6_cam_puts(" yuv422=");
    c6_cam_put_u32(if (s_last_jpeg_status.input_is_yuv422) 1 else 0);
    c6_cam_puts(" header=");
    c6_cam_put_u32(if (s_last_jpeg_status.header_output) 1 else 0);
    c6_cam_puts(" jpeg_enabled=");
    c6_cam_put_u32(if (s_last_jpeg_status.compression_enabled) 1 else 0);
    c6_cam_puts(" width=");
    c6_cam_put_u32(s_last_jpeg_status.compression_width);
    c6_cam_puts(" height=");
    c6_cam_put_u32(s_last_jpeg_status.compression_height);
    c6_cam_puts(" ctrl01=");
    c6_cam_put_u32(s_last_jpeg_status.jpeg_ctrl01);
    c6_cam_puts(" vfifo00=");
    c6_cam_put_u32(s_last_jpeg_status.vfifo_ctrl00);
    c6_cam_puts(" href_min=");
    c6_cam_put_u32(s_last_jpeg_status.href_minimum_blanking);
}

pub export fn c6_cam_camera_report_last_error() callconv(.c) void {
    reportSccbState();
    reportSensorRegisters();
    if (!s_camera_initialized) return;
    reportCaptureEvents();
    c6_cam_puts(" sensor_status=");
    c6_cam_puts(ra8_err_to_str(s_last_jpeg_status_err));
    reportJpegStatusDetail();
}
