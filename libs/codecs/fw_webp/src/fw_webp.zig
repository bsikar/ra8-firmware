//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap pure-Zig WebP (VP8 / VP8L) decode API over `fw_webp.core`.

const std = @import("std");
const fw_core = @import("fw_core");
const imgdec = @import("fw_imgdec");
pub const core = @import("core/root.zig");
pub const fixture = @import("webp_fixture.zig");
pub const imgdec_adapter = @import("fw_webp_imgdec.zig");

pub const Scratch = imgdec.Scratch;

pub const Error = error{
    EmptyInput,
    DimensionTooLarge,
    OutputTooSmall,
    InvalidScratch,
    InvalidStream,
};

pub const Dimensions = struct {
    width: u32,
    height: u32,
};

pub const ok: u16 = fw_core.err.ok;
pub const err_invalid_arg: u16 = fw_core.err.invalid_arg;
pub const err_not_supported: u16 = fw_core.err.not_supported;
pub const err_validation_failed: u16 = fw_core.err.validation_failed;
pub const err_range_check_failed: u16 = fw_core.err.k_ra8_err_range_check_failed;
pub const err_null_ptr: u16 = fw_core.err.null_ptr;

/// Max accepted width/height in pixels per axis.
pub const max_dim: u32 = 8192;
/// Output bytes per pixel (RGBA8888).
pub const bytes_per_px: u32 = 4;

const webp_tag: [*:0]const u8 = "WEBP";

fn logError(message: [*:0]const u8) void {
    fw_core.log.emitError(webp_tag, message);
}

pub fn toErrCode(err: Error) u16 {
    return switch (err) {
        error.EmptyInput => err_invalid_arg,
        error.DimensionTooLarge => err_not_supported,
        error.OutputTooSmall => err_range_check_failed,
        error.InvalidScratch, error.InvalidStream => err_validation_failed,
    };
}

/// Read a WebP header's pixel dimensions without decoding the body.
pub fn getInfo(data: []const u8) Error!Dimensions {
    if (data.len == 0) {
        logError("empty WebP buffer");
        return error.EmptyInput;
    }
    const info = core.probeWithLimit(data, max_dim) catch |err| switch (err) {
        error.DimensionTooLarge => {
            logError("WebP dimension exceeds cap");
            return error.DimensionTooLarge;
        },
        else => return error.InvalidStream,
    };
    return .{ .width = info.width, .height = info.height };
}

fn validateOutput(data: []const u8, out_stride: usize, out_capacity: usize) Error!Dimensions {
    const dims = try getInfo(data);
    if (out_stride > std.math.maxInt(i32)) {
        logError("output stride exceeds i32 max");
        return error.OutputTooSmall;
    }
    const min_stride = std.math.mul(usize, @as(usize, dims.width), bytes_per_px) catch {
        logError("output buffer size overflows");
        return error.OutputTooSmall;
    };
    const needed = std.math.mul(usize, @as(usize, dims.height), out_stride) catch {
        logError("output buffer size overflows");
        return error.OutputTooSmall;
    };
    if (out_stride < min_stride or needed > out_capacity) {
        logError("output buffer too small");
        return error.OutputTooSmall;
    }
    return dims;
}

/// Decode a WebP into a caller-owned RGBA8888 buffer using `scratch`, heap-free.
pub fn decodeRgba(
    data: []const u8,
    scratch: *Scratch,
    out_rgba: []u8,
    out_stride: usize,
) Error!Dimensions {
    _ = try validateOutput(data, out_stride, out_rgba.len);
    const base = scratch.base orelse return error.InvalidScratch;
    if (scratch.cap == 0) return error.InvalidScratch;

    var arena = core.ScratchArena.init(base[0..scratch.cap]);
    const info = core.decodeRgba(
        data,
        &arena,
        out_rgba,
        out_stride,
        .{ .max_dim = max_dim },
    ) catch |err| {
        scratch.offset = arena.offset;
        scratch.live = 0;
        if (arena.high_water > scratch.high_water) scratch.high_water = arena.high_water;
        return switch (err) {
            error.DimensionTooLarge, error.UnsupportedAnimation => error.DimensionTooLarge,
            error.OutputBufferTooSmall, error.InvalidStride => error.OutputTooSmall,
            else => error.InvalidStream,
        };
    };

    scratch.offset = arena.offset;
    scratch.live = 0;
    if (arena.high_water > scratch.high_water) scratch.high_water = arena.high_water;
    return .{ .width = info.width, .height = info.height };
}

pub fn getInfoCode(data: []const u8, out_w: *u32, out_h: *u32) u16 {
    const dims = getInfo(data) catch |e| return toErrCode(e);
    out_w.* = dims.width;
    out_h.* = dims.height;
    return ok;
}

pub fn decodeRgbaCode(
    data: []const u8,
    scratch: *Scratch,
    out_rgba: []u8,
    out_stride: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) u16 {
    const dims = decodeRgba(data, scratch, out_rgba, out_stride) catch |e| return toErrCode(e);
    if (out_w) |p| p.* = dims.width;
    if (out_h) |p| p.* = dims.height;
    return ok;
}

const testing = std.testing;

var decode_storage: [64 * 1024]u8 align(16) = undefined;

fn freshScratch() Scratch {
    return .{ .base = &decode_storage, .cap = decode_storage.len };
}

fn oversizedHeader(w: u32, h: u32) [25]u8 {
    var out: [25]u8 = undefined;
    @memcpy(out[0..4], "RIFF");
    std.mem.writeInt(u32, out[4..8], 17, .little);
    @memcpy(out[8..12], "WEBP");
    @memcpy(out[12..16], "VP8L");
    std.mem.writeInt(u32, out[16..20], 5, .little);
    out[20] = 0x2F;
    const packed_bits: u32 = ((w - 1) & 0x3FFF) | (((h - 1) & 0x3FFF) << 14);
    std.mem.writeInt(u32, out[21..25], packed_bits, .little);
    return out;
}

test "getInfo reads lossless and lossy dimensions" {
    const lossless = try getInfo(&fixture.lossless);
    try testing.expectEqual(@as(u32, fixture.lossless_w), lossless.width);
    try testing.expectEqual(@as(u32, fixture.lossless_h), lossless.height);

    const lossy = try getInfo(&fixture.lossy);
    try testing.expectEqual(@as(u32, fixture.lossless_w), lossy.width);
    try testing.expectEqual(@as(u32, fixture.lossless_h), lossy.height);
}

test "getInfo rejects empty, non-WebP, and oversized headers" {
    try testing.expectError(error.EmptyInput, getInfo(&.{}));
    const not_webp = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };
    try testing.expectError(error.InvalidStream, getInfo(&not_webp));
    const oversized = oversizedHeader(8193, 2);
    try testing.expectError(error.DimensionTooLarge, getInfo(&oversized));
}

test "decodeRgba fills the buffer exactly on a lossless image" {
    const stride: usize = fixture.lossless_w * bytes_per_px;
    const cap: usize = fixture.lossless_h * stride;
    var pixels: [cap]u8 = undefined;
    @memset(&pixels, 0xAA);
    var scratch = freshScratch();

    const dims = try decodeRgba(&fixture.lossless, &scratch, &pixels, stride);
    try testing.expectEqual(@as(u32, fixture.lossless_w), dims.width);
    try testing.expectEqual(@as(u32, fixture.lossless_h), dims.height);
    try testing.expectEqualSlices(u8, &fixture.lossless_expected_rgba, &pixels);
    try testing.expect(scratch.offset == 0 and scratch.live == 0);
    try testing.expect(scratch.high_water > 0);
}

test "decodeRgba decodes lossy and rejects bad stride, capacity, scratch, and corrupt data" {
    const stride: usize = fixture.lossless_w * bytes_per_px;
    var pixels: [fixture.lossless_h * stride]u8 = undefined;
    var scratch = freshScratch();
    _ = try decodeRgba(&fixture.lossy, &scratch, &pixels, stride);

    try testing.expectError(error.OutputTooSmall, decodeRgba(&fixture.lossless, &scratch, &pixels, stride - 1));
    try testing.expectError(error.OutputTooSmall, decodeRgba(&fixture.lossless, &scratch, pixels[0 .. pixels.len - 1], stride));

    var bad_scratch = Scratch{ .base = null, .cap = 64 };
    try testing.expectError(error.InvalidScratch, decodeRgba(&fixture.lossless, &bad_scratch, &pixels, stride));
    var zero_scratch = Scratch{ .base = &decode_storage, .cap = 0 };
    try testing.expectError(error.InvalidScratch, decodeRgba(&fixture.lossless, &zero_scratch, &pixels, stride));

    var corrupt = fixture.lossless;
    corrupt[corrupt.len - 4] ^= 0xFF;
    try testing.expectError(error.InvalidStream, decodeRgba(&corrupt, &scratch, &pixels, stride));
}
