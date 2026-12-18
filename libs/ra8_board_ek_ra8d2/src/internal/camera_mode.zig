//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The DVP capture policy for the OV5640 on J35: which CEU descriptor each
//! supported mode wants, and how much buffer it costs. Pure, no hardware
//! access and no HAL calls, so every field here is checkable by reading it
//! back.

const ceu_types = @import("ceu_types.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;
pub const Config = ceu_types.Config;
pub const BoardConfig = ceu_types.BoardConfig;

const Ceu = ceu_types.Ceu;

/// `ra8_board_camera_mode_t`.
pub const Mode = struct {
    pub const vga_uyvy: u8 = 0;
    pub const vga_jpeg: u8 = 1;
    /// Number of validated modes.
    pub const count: u8 = 2;
};

/// Geometry and timing shared by both modes.
pub const Sensor = struct {
    pub const vga_width: u16 = 640;
    pub const vga_height: u16 = 480;
    /// Packed UYVY sample pair.
    pub const uyvy_bytes_per_px: u8 = 2;
    /// Gated byte stream.
    pub const jpeg_bytes_per_px: u8 = 1;
    /// OV5640 input clock.
    pub const xclk_hz: u32 = 24_000_000;
    /// Delay after routing before the sensor is usable.
    pub const settle_ms: u32 = 100;
    pub const uyvy_poll_ms: u32 = 5;
    pub const uyvy_poll_tries: u32 = 800;
    pub const jpeg_poll_ms: u32 = 2;
    pub const jpeg_poll_tries: u32 = 2000;
};

/// Bytes one packed UYVY frame occupies.
const packed_frame_bytes: u32 =
    @as(u32, Sensor.vga_width) * @as(u32, Sensor.vga_height) * Sensor.uyvy_bytes_per_px;

const all_rising = ceu_types.EdgeInfo{
    .data = Ceu.edge_rising,
    .hsync = Ceu.edge_rising,
    .vsync = Ceu.edge_rising,
    .field = Ceu.edge_rising,
};

/// Packed UYVY: synchronous fetch of one 640x480 frame over the 8-bit DVP,
/// high-active syncs, everything latched on the rising edge, 32-byte bursts.
/// The word and dword swaps put memory in the UYVY order the software
/// converter reads. Clip-only scale block, no scale-down.
fn vgaUyvy(frame_bytes_max: u32) BoardConfig {
    const stride: u16 = Sensor.vga_width * Sensor.uyvy_bytes_per_px;
    return .{
        .ceu = .{
            .width_px = Sensor.vga_width,
            .height_px = Sensor.vga_height,
            .x_capture_px = stride,
            .y_capture_lines = Sensor.vga_height,
            .dst_stride = stride,
            .bytes_per_pixel = Sensor.uyvy_bytes_per_px,
            .capture_format = Ceu.fmt_data_synchronous,
            .capture_mode = Ceu.capture_single,
            .data_bus = Ceu.bus_8_bit,
            .hsync_polarity = Ceu.pol_high_active,
            .vsync_polarity = Ceu.pol_high_active,
            .field_polarity = Ceu.pol_high_active,
            .input_order = Ceu.input_cb0_y0_cr0_y1,
            .output_format = Ceu.output_ycbcr_422,
            .burst_mode = Ceu.burst_32,
            .first_field = Ceu.field_immediate,
            .edge = all_rising,
            .byte_swap = .{ .swap_8_bit = false, .swap_16_bit = true, .swap_32_bit = true },
            .scale = .{ .h_output_clip = Sensor.vga_width, .v_output_clip = Sensor.vga_height },
        },
        .frame_bytes_max = frame_bytes_max,
        .stride_bytes = stride,
        .poll_interval_ms = Sensor.uyvy_poll_ms,
        .poll_attempts = Sensor.uyvy_poll_tries,
        .xclk_hz = Sensor.xclk_hz,
        .settle_ms = Sensor.settle_ms,
        .width_px = Sensor.vga_width,
        .height_px = Sensor.vga_height,
    };
}

/// Sensor JPEG: a gated byte stream rather than a raster, so the frame has no
/// stride and the capacity becomes the data-enable firewall window. 256-byte
/// bursts, every swap on.
fn vgaJpeg(frame_bytes_max: u32) BoardConfig {
    return .{
        .ceu = .{
            .width_px = Sensor.vga_width,
            .height_px = Sensor.vga_height,
            .x_capture_px = Sensor.vga_width,
            .y_capture_lines = Sensor.vga_height,
            .dst_stride = Sensor.vga_width,
            .bytes_per_pixel = Sensor.jpeg_bytes_per_px,
            .capture_format = Ceu.fmt_data_enable,
            .capture_mode = Ceu.capture_single,
            .data_bus = Ceu.bus_8_bit,
            .hsync_polarity = Ceu.pol_high_active,
            .vsync_polarity = Ceu.pol_high_active,
            .field_polarity = Ceu.pol_high_active,
            .input_order = Ceu.input_cb0_y0_cr0_y1,
            .output_format = Ceu.output_ycbcr_422,
            .burst_mode = Ceu.burst_256,
            .first_field = Ceu.field_immediate,
            .edge = all_rising,
            .byte_swap = .{ .swap_8_bit = true, .swap_16_bit = true, .swap_32_bit = true },
            .image_area_size = frame_bytes_max,
        },
        .frame_bytes_max = frame_bytes_max,
        .stride_bytes = 0,
        .poll_interval_ms = Sensor.jpeg_poll_ms,
        .poll_attempts = Sensor.jpeg_poll_tries,
        .xclk_hz = Sensor.xclk_hz,
        .settle_ms = Sensor.settle_ms,
        .width_px = Sensor.vga_width,
        .height_px = Sensor.vga_height,
    };
}

/// Resolve a mode to its capture policy, refusing a buffer that cannot hold
/// what the mode produces. Only UYVY has a knowable frame size; a JPEG frame
/// is whatever the sensor emits, so any non-zero capacity is accepted and
/// becomes the firewall window.
pub fn get(mode: u8, frame_bytes_max: u32, out_config: *BoardConfig) u32 {
    if (mode >= Mode.count) return Err.invalid_arg;
    if (frame_bytes_max == 0) return Err.invalid_size;

    if (mode == Mode.vga_uyvy) {
        if (frame_bytes_max < packed_frame_bytes) return Err.invalid_size;
        out_config.* = vgaUyvy(frame_bytes_max);
        return Err.ok;
    }
    out_config.* = vgaJpeg(frame_bytes_max);
    return Err.ok;
}

// --- tests ---

const std = @import("std");
const camera_mode = @This();

fn getOk(mode: u8, capacity: u32) camera_mode.BoardConfig {
    var cfg: camera_mode.BoardConfig = undefined;
    const err = camera_mode.get(mode, capacity, &cfg);
    std.debug.assert(err == Err.ok);
    return cfg;
}

test "a mode at or past the count is refused" {
    var cfg: camera_mode.BoardConfig = undefined;
    try std.testing.expectEqual(Err.invalid_arg, camera_mode.get(Mode.count, 0xDEAD, &cfg));
    try std.testing.expectEqual(Err.invalid_arg, camera_mode.get(0xFF, 0xDEAD, &cfg));
}

test "a zero capacity is refused for either mode" {
    var cfg: camera_mode.BoardConfig = undefined;
    try std.testing.expectEqual(Err.invalid_size, camera_mode.get(Mode.vga_uyvy, 0, &cfg));
    try std.testing.expectEqual(Err.invalid_size, camera_mode.get(Mode.vga_jpeg, 0, &cfg));
}

test "UYVY refuses a buffer under one packed frame and accepts exactly one" {
    var cfg: camera_mode.BoardConfig = undefined;
    try std.testing.expectEqual(614_400, camera_mode.packed_frame_bytes);
    try std.testing.expectEqual(
        Err.invalid_size,
        camera_mode.get(Mode.vga_uyvy, camera_mode.packed_frame_bytes - 1, &cfg),
    );
    try std.testing.expectEqual(
        Err.ok,
        camera_mode.get(Mode.vga_uyvy, camera_mode.packed_frame_bytes, &cfg),
    );
}

test "JPEG takes any non-zero capacity, however small" {
    var cfg: camera_mode.BoardConfig = undefined;
    try std.testing.expectEqual(Err.ok, camera_mode.get(Mode.vga_jpeg, 1, &cfg));
    try std.testing.expectEqual(1, cfg.frame_bytes_max);
    try std.testing.expectEqual(1, cfg.ceu.image_area_size);
}

test "the out parameter is untouched when the call is refused" {
    var cfg: camera_mode.BoardConfig = undefined;
    cfg.frame_bytes_max = 0xA5A5;
    _ = camera_mode.get(Mode.count, 0xDEAD, &cfg);
    try std.testing.expectEqual(0xA5A5, cfg.frame_bytes_max);
    _ = camera_mode.get(Mode.vga_uyvy, 0, &cfg);
    try std.testing.expectEqual(0xA5A5, cfg.frame_bytes_max);
}

test "UYVY descriptor" {
    const cfg = getOk(Mode.vga_uyvy, 0xDEAD_BEEF);
    const ceu = cfg.ceu;

    try std.testing.expectEqual(640, ceu.width_px);
    try std.testing.expectEqual(480, ceu.height_px);
    try std.testing.expectEqual(0, ceu.x_start_px);
    try std.testing.expectEqual(0, ceu.y_start_px);
    try std.testing.expectEqual(1280, ceu.x_capture_px);
    try std.testing.expectEqual(480, ceu.y_capture_lines);
    try std.testing.expectEqual(1280, ceu.dst_stride);
    try std.testing.expectEqual(0, ceu.frame_drop);
    try std.testing.expectEqual(2, ceu.bytes_per_pixel);
    try std.testing.expectEqual(0, ceu.interrupts);

    try std.testing.expectEqual(1, ceu.capture_format);
    try std.testing.expectEqual(0, ceu.capture_mode);
    try std.testing.expectEqual(0, ceu.data_bus);
    try std.testing.expectEqual(0, ceu.hsync_polarity);
    try std.testing.expectEqual(0, ceu.vsync_polarity);
    try std.testing.expectEqual(0, ceu.field_polarity);
    try std.testing.expectEqual(0, ceu.input_order);
    try std.testing.expectEqual(1, ceu.output_format);
    try std.testing.expectEqual(0, ceu.burst_mode);
    try std.testing.expectEqual(0, ceu.first_field);

    try std.testing.expectEqual(0, ceu.edge.data);
    try std.testing.expectEqual(0, ceu.edge.hsync);
    try std.testing.expectEqual(0, ceu.edge.vsync);
    try std.testing.expectEqual(0, ceu.edge.field);

    try std.testing.expectEqual(false, ceu.byte_swap.swap_8_bit);
    try std.testing.expectEqual(true, ceu.byte_swap.swap_16_bit);
    try std.testing.expectEqual(true, ceu.byte_swap.swap_32_bit);

    try std.testing.expectEqual(0, ceu.scale.h_mantissa);
    try std.testing.expectEqual(0, ceu.scale.h_fraction);
    try std.testing.expectEqual(0, ceu.scale.v_mantissa);
    try std.testing.expectEqual(0, ceu.scale.v_fraction);
    try std.testing.expectEqual(640, ceu.scale.h_output_clip);
    try std.testing.expectEqual(480, ceu.scale.v_output_clip);

    try std.testing.expectEqual(false, ceu.interlace);
    try std.testing.expectEqual(false, ceu.one_field_only);
    try std.testing.expectEqual(false, ceu.bundle_write);
    try std.testing.expectEqual(false, ceu.low_pass_filter);
    try std.testing.expectEqual(0, ceu.image_area_size);

    try std.testing.expectEqual(0xDEAD_BEEF, cfg.frame_bytes_max);
    try std.testing.expectEqual(1280, cfg.stride_bytes);
    try std.testing.expectEqual(5, cfg.poll_interval_ms);
    try std.testing.expectEqual(800, cfg.poll_attempts);
    try std.testing.expectEqual(24_000_000, cfg.xclk_hz);
    try std.testing.expectEqual(100, cfg.settle_ms);
    try std.testing.expectEqual(640, cfg.width_px);
    try std.testing.expectEqual(480, cfg.height_px);
}

test "JPEG descriptor" {
    const cfg = getOk(Mode.vga_jpeg, 0x4000);
    const ceu = cfg.ceu;

    try std.testing.expectEqual(640, ceu.width_px);
    try std.testing.expectEqual(480, ceu.height_px);
    try std.testing.expectEqual(640, ceu.x_capture_px);
    try std.testing.expectEqual(480, ceu.y_capture_lines);
    try std.testing.expectEqual(640, ceu.dst_stride);
    try std.testing.expectEqual(1, ceu.bytes_per_pixel);

    try std.testing.expectEqual(2, ceu.capture_format);
    try std.testing.expectEqual(0, ceu.capture_mode);
    try std.testing.expectEqual(3, ceu.burst_mode);
    try std.testing.expectEqual(1, ceu.output_format);

    try std.testing.expectEqual(true, ceu.byte_swap.swap_8_bit);
    try std.testing.expectEqual(true, ceu.byte_swap.swap_16_bit);
    try std.testing.expectEqual(true, ceu.byte_swap.swap_32_bit);

    try std.testing.expectEqual(0, ceu.scale.h_output_clip);
    try std.testing.expectEqual(0, ceu.scale.v_output_clip);
    try std.testing.expectEqual(0x4000, ceu.image_area_size);

    try std.testing.expectEqual(0x4000, cfg.frame_bytes_max);
    try std.testing.expectEqual(0, cfg.stride_bytes);
    try std.testing.expectEqual(2, cfg.poll_interval_ms);
    try std.testing.expectEqual(2000, cfg.poll_attempts);
    try std.testing.expectEqual(24_000_000, cfg.xclk_hz);
    try std.testing.expectEqual(100, cfg.settle_ms);
}

test "the two modes differ exactly where the fetch style differs" {
    const uyvy = getOk(Mode.vga_uyvy, 0x10_0000);
    const jpeg = getOk(Mode.vga_jpeg, 0x10_0000);

    try std.testing.expectEqual(uyvy.ceu.width_px, jpeg.ceu.width_px);
    try std.testing.expectEqual(uyvy.ceu.height_px, jpeg.ceu.height_px);
    try std.testing.expectEqual(uyvy.xclk_hz, jpeg.xclk_hz);
    try std.testing.expectEqual(uyvy.settle_ms, jpeg.settle_ms);

    try std.testing.expect(uyvy.ceu.capture_format != jpeg.ceu.capture_format);
    try std.testing.expect(uyvy.ceu.burst_mode != jpeg.ceu.burst_mode);
    try std.testing.expect(uyvy.ceu.bytes_per_pixel != jpeg.ceu.bytes_per_pixel);
    try std.testing.expect(uyvy.stride_bytes != jpeg.stride_bytes);
    try std.testing.expect(uyvy.ceu.byte_swap.swap_8_bit != jpeg.ceu.byte_swap.swap_8_bit);
}

test "the mirrored descriptor matches the C layout the HAL expects" {
    try std.testing.expectEqual(4, @alignOf(Config));
    try std.testing.expectEqual(0, @offsetOf(Config, "width_px"));
    try std.testing.expectEqual(14, @offsetOf(Config, "frame_drop"));
    try std.testing.expectEqual(16, @offsetOf(Config, "interrupts"));
    try std.testing.expectEqual(20, @offsetOf(Config, "capture_format"));
    try std.testing.expectEqual(30, @offsetOf(Config, "edge"));
    try std.testing.expectEqual(34, @offsetOf(Config, "byte_swap"));
    try std.testing.expectEqual(38, @offsetOf(Config, "scale"));
    try std.testing.expectEqual(50, @offsetOf(Config, "interlace"));
    try std.testing.expectEqual(56, @offsetOf(Config, "image_area_size"));
    try std.testing.expectEqual(60, @sizeOf(Config));

    const Board = camera_mode.BoardConfig;
    try std.testing.expectEqual(0, @offsetOf(Board, "ceu"));
    try std.testing.expectEqual(60, @offsetOf(Board, "frame_bytes_max"));
    try std.testing.expectEqual(84, @offsetOf(Board, "width_px"));
    try std.testing.expectEqual(88, @sizeOf(Board));
}
