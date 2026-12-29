//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared camera/CEU/OV5640 ABI types and helpers for C6 camera examples
//! (`c6_camera_livestream` and `c6_camera_mjpeg`).

const board = @import("ra8_board");
const hal = @import("ra8_hal");

pub const C6CamFrameTiming = extern struct {
    timestamp_ms: u32 = 0,
    capture_ms: u32 = 0,
    convert_ms: u32 = 0,
    encode_ms: u32 = 0,
};

pub const DelayFn = *const fn (?*anyopaque, u32) callconv(.c) void;
pub const WriteFn = *const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) u16;
pub const ReadFn = *const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) u16;
pub const TransferFn = *const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) u16;

pub const Ra8I2cBusOps = extern struct {
    write: ?WriteFn = null,
    read: ?ReadFn = null,
    transfer: ?TransferFn = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8Ov5640Bus = extern struct {
    read_reg: ?*const anyopaque = null,
    write_reg: ?*const anyopaque = null,
    delay_ms: ?DelayFn = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8Ov5640 = extern struct {
    bus: Ra8Ov5640Bus = .{},
    address: u8 = 0,
    initialized: bool = false,
};

pub const Ra8Ov5640I2cCtx = extern struct {
    bus: Ra8I2cBusOps = .{},
};

pub const Ra8CeuEdgeInfo = extern struct {
    data: u8 = 0,
    hsync: u8 = 0,
    vsync: u8 = 0,
    field: u8 = 0,
};

pub const Ra8CeuByteSwap = extern struct {
    swap_8_bit: bool = false,
    swap_16_bit: bool = false,
    swap_32_bit: bool = false,
};

pub const Ra8CeuScale = extern struct {
    h_mantissa: u16 = 0,
    h_fraction: u16 = 0,
    v_mantissa: u16 = 0,
    v_fraction: u16 = 0,
    h_output_clip: u16 = 0,
    v_output_clip: u16 = 0,
};

pub const Ra8CeuConfig = extern struct {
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

pub const Ra8CameraBuffer = extern struct {
    data: ?[*]u8 = null,
    capacity: u32 = 0,
};

pub const Ra8CameraFrame = extern struct {
    data: ?[*]const u8 = null,
    bytes: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

pub const Ra8CameraInfo = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

pub const Ra8CameraSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8CameraCodec = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8CameraSourceCeuCfg = extern struct {
    ceu: Ra8CeuConfig = .{},
    output: Ra8CameraInfo = .{},
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
};

pub const Ra8CameraSourceCeuState = extern struct {
    info: Ra8CameraInfo = .{},
    capture_format: u8 = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    last_events: u32 = 0,
    initialized: bool = false,
};

pub fn cameraDelayMs(ctx: ?*anyopaque, milliseconds: u32) callconv(.c) void {
    board.camera.delayMs(ctx, milliseconds);
}

// COMPAT(@w5a-integrator): expose `fw_camera_source_ceu_get_last_events` on `ra8_hal.direct`.
pub fn fw_camera_source_ceu_get_last_events(state: *const Ra8CameraSourceCeuState, out_events: *u32) u16 {
    return hal.abi.fw_camera_source_ceu_get_last_events(state, out_events);
}

pub fn c6_cam_puts(text: [*:0]const u8) void {
    var len: usize = 0;
    while (len < 1024 and text[len] != 0) : (len += 1) {}
    _ = board.abi.ra8_board_uart_console_write(text, len);
}

pub fn c6_cam_put_u32(value: u32) void {
    var buf: [10]u8 = undefined;
    var n = value;
    var i: usize = buf.len;
    if (n == 0) {
        i -= 1;
        buf[i] = '0';
    } else {
        while (n != 0) {
            i -= 1;
            buf[i] = @intCast('0' + (n % 10));
            n /= 10;
        }
    }
    _ = board.abi.ra8_board_uart_console_write(buf[i..].ptr, buf.len - i);
}
