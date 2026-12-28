//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CEU geometry, format and destination register packing (RA8FW-593).
//! Pure: registers are written through an ops value with write32(off, v).
//! HUM Ch 60.2.1 to 60.2.22, p 3638 to 3669.

pub const off_capcr: usize = 0x04;
const off_camcr: usize = 0x08;
const off_cmcyr: usize = 0x0C;
pub const off_camor: usize = 0x10;
pub const off_capwr: usize = 0x14;
const off_caifr: usize = 0x18;
pub const off_cflcr: usize = 0x30;
pub const off_cfszr: usize = 0x34;
pub const off_cdwdr: usize = 0x38;
pub const off_cfwcr: usize = 0x5C;
pub const off_clfcr: usize = 0x60;
pub const off_cdocr: usize = 0x64;
pub const off_cetcr: usize = 0x74;

/// `k_ra8_ceu_fmt_data_enable` (variable-length JPEG framing).
pub const fmt_data_enable: u8 = 2;
/// `k_ra8_ceu_capture_continuous`.
pub const capture_continuous: u8 = 1;

pub const ByteSwap = extern struct { swap_8_bit: bool = false, swap_16_bit: bool = false, swap_32_bit: bool = false };
pub const Edge = extern struct { data: u8 = 0, hsync: u8 = 0, vsync: u8 = 0, field: u8 = 0 };
pub const Scale = extern struct {
    h_mantissa: u16 = 0,
    h_fraction: u16 = 0,
    v_mantissa: u16 = 0,
    v_fraction: u16 = 0,
    h_output_clip: u16 = 0,
    v_output_clip: u16 = 0,
};

/// `ra8_ceu_config_t`; the enum fields are `enum : uint8_t`.
pub const Config = extern struct {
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
    edge: Edge = .{},
    byte_swap: ByteSwap = .{},
    scale: Scale = .{},
    interlace: bool = false,
    one_field_only: bool = false,
    bundle_write: bool = false,
    low_pass_filter: bool = false,
    image_area_size: u32 = 0,
};

fn sh(v: anytype, comptime n: u5) u32 {
    return @as(u32, v) << n;
}

fn bit(b: bool, comptime n: u5) u32 {
    return @as(u32, @intFromBool(b)) << n;
}

/// CAMCR, HUM 60.2.2 p 3638.
fn packCamcr(c: *const Config) u32 {
    return sh(c.hsync_polarity, 0) | sh(c.vsync_polarity, 1) | sh(c.capture_format, 4) |
        sh(c.input_order, 8) | sh(c.data_bus, 12) | sh(c.field_polarity, 16) |
        sh(c.edge.data, 24) | sh(c.edge.field, 25) | sh(c.edge.hsync, 26) | sh(c.edge.vsync, 27);
}

/// CAPCR, HUM 60.2.1.
fn packCapcr(c: *const Config) u32 {
    return bit(c.capture_mode == capture_continuous, 16) | sh(c.burst_mode, 20) | sh(c.frame_drop, 24);
}

/// CAIFR, HUM 60.2.7.
fn packCaifr(c: *const Config) u32 {
    return sh(c.first_field, 0) | bit(c.one_field_only, 4) | bit(c.interlace, 8);
}

/// CFLCR, HUM 60.2.10: HFRAC[11:0], HMANT[15:12], VFRAC[27:16], VMANT[31:28].
fn packCflcr(c: *const Config) u32 {
    const s = c.scale;
    return (sh(s.h_fraction, 0) & 0x0000_0FFF) | (sh(s.h_mantissa, 12) & 0x0000_F000) |
        (sh(s.v_fraction, 16) & 0x0FFF_0000) | (sh(s.v_mantissa, 28) & 0xF000_0000);
}

/// CFSZR, HUM 60.2.11 p 3653.
fn packCfszr(c: *const Config) u32 {
    return (sh(c.scale.h_output_clip, 0) & 0x0000_0FFF) | (sh(c.scale.v_output_clip, 16) & 0x0FFF_0000);
}

/// CDOCR, HUM 60.2.20 p 3662.
fn packCdocr(c: *const Config) u32 {
    const b = c.byte_swap;
    return bit(b.swap_8_bit, 0) | bit(b.swap_16_bit, 1) | bit(b.swap_32_bit, 2) |
        (sh(c.output_format, 4) & (1 << 4)) | bit(c.bundle_write, 16);
}

fn outputWidthPx(c: *const Config) u16 {
    if (c.scale.h_output_clip != 0) return c.scale.h_output_clip;
    if (c.x_capture_px != 0) return c.x_capture_px;
    return c.width_px;
}

/// Bytes per output line; 0 in data-enable (JPEG) mode.
pub fn minStrideBytes(c: *const Config) u32 {
    if (c.capture_format == fmt_data_enable) return 0;
    return @as(u32, outputWidthPx(c)) * c.bytes_per_pixel;
}

/// CMCYR, CAMOR, CAPWR (HUM 60.2.4 to 60.2.6). Data-enable fetch uses none
/// of them, so they are zeroed there.
pub fn programGeometry(regs: anytype, c: *const Config) void {
    if (c.capture_format == fmt_data_enable) {
        regs.write32(off_cmcyr, 0);
        regs.write32(off_camor, 0);
        regs.write32(off_capwr, 0);
        return;
    }
    regs.write32(off_cmcyr, sh(c.height_px, 16) | c.width_px);
    regs.write32(off_camor, sh(c.y_start_px, 16) | c.x_start_px);
    const hwdth = if (c.x_capture_px != 0) c.x_capture_px else c.width_px;
    const vwdth = if (c.y_capture_lines != 0) c.y_capture_lines else c.height_px;
    regs.write32(off_capwr, sh(vwdth, 16) | hwdth);
}

pub fn programFormat(regs: anytype, c: *const Config) void {
    regs.write32(off_cflcr, packCflcr(c));
    regs.write32(off_caifr, packCaifr(c));
    regs.write32(off_capcr, packCapcr(c));
    regs.write32(off_camcr, packCamcr(c));
}

/// CFSZR, CDWDR (falls back to the minimum stride), CFWCR, CLFCR, CDOCR, CETCR.
pub fn programDestination(regs: anytype, c: *const Config) void {
    regs.write32(off_cfszr, packCfszr(c));
    regs.write32(off_cdwdr, if (c.dst_stride != 0) c.dst_stride else minStrideBytes(c));
    regs.write32(off_cfwcr, 0);
    regs.write32(off_clfcr, @intFromBool(c.low_pass_filter));
    regs.write32(off_cdocr, packCdocr(c));
    regs.write32(off_cetcr, 0);
}

const std = @import("std");
const ceu = @This();

/// Records every write in order.
const Regs = struct {
    offs: [8]usize = @splat(0),
    vals: [8]u32 = @splat(0),
    n: usize = 0,

    pub fn write32(self: *Regs, off: usize, v: u32) void {
        self.offs[self.n] = off;
        self.vals[self.n] = v;
        self.n += 1;
    }
};

fn base() ceu.Config {
    return std.mem.zeroInit(ceu.Config, .{ .width_px = 640, .height_px = 480, .bytes_per_pixel = 2 });
}

test "Config matches the 60-byte C layout" {
    try std.testing.expectEqual(@as(usize, 60), @sizeOf(ceu.Config));
    try std.testing.expectEqual(@as(usize, 20), @offsetOf(ceu.Config, "capture_format"));
    try std.testing.expectEqual(@as(usize, 30), @offsetOf(ceu.Config, "edge"));
    try std.testing.expectEqual(@as(usize, 34), @offsetOf(ceu.Config, "byte_swap"));
    try std.testing.expectEqual(@as(usize, 38), @offsetOf(ceu.Config, "scale"));
    try std.testing.expectEqual(@as(usize, 53), @offsetOf(ceu.Config, "low_pass_filter"));
}

test "packCamcr places every field at its HUM bit" {
    var c = base();
    c.hsync_polarity = 1;
    c.vsync_polarity = 1;
    c.capture_format = 1;
    c.input_order = 2;
    c.data_bus = 1;
    c.field_polarity = 1;
    c.edge = .{ .data = 1, .hsync = 1, .vsync = 1, .field = 1 };
    try std.testing.expectEqual(@as(u32, 0x0F01_1213), ceu.packCamcr(&c));
}

test "packCapcr, packCaifr and packCdocr" {
    var c = base();
    c.capture_mode = ceu.capture_continuous;
    c.burst_mode = 2;
    c.frame_drop = 3;
    try std.testing.expectEqual(@as(u32, 0x0321_0000), ceu.packCapcr(&c));
    c.first_field = 1;
    c.one_field_only = true;
    c.interlace = true;
    try std.testing.expectEqual(@as(u32, 0x111), ceu.packCaifr(&c));
    c.byte_swap = .{ .swap_8_bit = true, .swap_16_bit = false, .swap_32_bit = true };
    c.output_format = 3;
    c.bundle_write = true;
    try std.testing.expectEqual(@as(u32, 0x1_0015), ceu.packCdocr(&c));
}

test "packCflcr and packCfszr mask each field" {
    var c = base();
    c.scale = .{ .h_mantissa = 0x1F, .h_fraction = 0x1ABC, .v_mantissa = 0x13, .v_fraction = 0x1DEF, .h_output_clip = 0x1234, .v_output_clip = 0x0567 };
    try std.testing.expectEqual(@as(u32, 0x3DEF_FABC), ceu.packCflcr(&c));
    try std.testing.expectEqual(@as(u32, 0x0567_0234), ceu.packCfszr(&c));
}

test "minStrideBytes prefers the clip, then the capture width, and is 0 for JPEG" {
    var c = base();
    try std.testing.expectEqual(@as(u32, 1280), ceu.minStrideBytes(&c));
    c.x_capture_px = 320;
    try std.testing.expectEqual(@as(u32, 640), ceu.minStrideBytes(&c));
    c.scale.h_output_clip = 100;
    try std.testing.expectEqual(@as(u32, 200), ceu.minStrideBytes(&c));
    c.capture_format = ceu.fmt_data_enable;
    try std.testing.expectEqual(@as(u32, 0), ceu.minStrideBytes(&c));
}

test "programGeometry writes CMCYR, CAMOR and CAPWR, zeroed for JPEG" {
    var c = base();
    c.x_start_px = 8;
    c.y_start_px = 4;
    c.y_capture_lines = 240;
    var r = Regs{};
    ceu.programGeometry(&r, &c);
    try std.testing.expectEqualSlices(usize, &.{ ceu.off_cmcyr, ceu.off_camor, ceu.off_capwr }, r.offs[0..3]);
    try std.testing.expectEqualSlices(u32, &.{ 0x01E0_0280, 0x0004_0008, 0x00F0_0280 }, r.vals[0..3]);
    c.capture_format = ceu.fmt_data_enable;
    r = .{};
    ceu.programGeometry(&r, &c);
    try std.testing.expectEqualSlices(u32, &.{ 0, 0, 0 }, r.vals[0..3]);
}

test "programFormat writes CFLCR, CAIFR, CAPCR, CAMCR in order" {
    var c = base();
    c.interlace = true;
    var r = Regs{};
    ceu.programFormat(&r, &c);
    try std.testing.expectEqualSlices(usize, &.{ ceu.off_cflcr, ceu.off_caifr, ceu.off_capcr, ceu.off_camcr }, r.offs[0..4]);
    try std.testing.expectEqual(@as(u32, 0x100), r.vals[1]);
}

test "programDestination falls back to the minimum stride and sets CLFCR" {
    var c = base();
    c.low_pass_filter = true;
    var r = Regs{};
    ceu.programDestination(&r, &c);
    try std.testing.expectEqual(@as(usize, 6), r.n);
    try std.testing.expectEqualSlices(usize, &.{ ceu.off_cfszr, ceu.off_cdwdr, ceu.off_cfwcr, ceu.off_clfcr, ceu.off_cdocr, ceu.off_cetcr }, r.offs[0..6]);
    try std.testing.expectEqualSlices(u32, &.{ 0, 1280, 0, 1, 0, 0 }, r.vals[0..6]);
    c.dst_stride = 2048;
    r = .{};
    ceu.programDestination(&r, &c);
    try std.testing.expectEqual(@as(u32, 2048), r.vals[1]);
}
