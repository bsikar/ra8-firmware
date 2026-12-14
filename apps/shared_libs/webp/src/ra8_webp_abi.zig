//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap WebP (VP8 / VP8L) decode facade over the first-party Zig WebP
//! decoder (`apps/shared_libs/zig_webp`, RA8FW-1591). Every C/Zig consumer
//! reaches WebP through the `ra8_err_t` C ABI here with caller-owned scratch.

const std = @import("std");
const ra8_core = @import("ra8_core");
const zig_webp = @import("zig_webp");
pub const arena = @import("ra8_webp_arena_abi.zig");
pub const fixture = @import("webp_fixture.zig");
const imgdec = @import("ra8_webp_imgdec_abi.zig");

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_not_supported: u16 = 0x107;
pub const err_validation_failed: u16 = 0x501;
pub const err_range_check_failed: u16 = 0x503;
pub const err_null_ptr: u16 = 0x504;

/// Max accepted width/height, pixels/axis (k_ra8_webp_max_dim).
const max_dim: u32 = 8192;
/// Output bytes per pixel, RGBA8888 (k_ra8_webp_bytes_per_px).
pub const bytes_per_px: u32 = 4;

const webp_tag: [*:0]const u8 = "WEBP";

fn logError(message: [*:0]const u8) void {
    ra8_core.log.emitError(webp_tag, message);
}

/// Read a WebP header's pixel dimensions without decoding the body.
pub export fn ra8_webp_get_info(data: ?[*]const u8, size: usize, out_w: ?*u32, out_h: ?*u32) callconv(.c) u16 {
    if (data == null or out_w == null or out_h == null) {
        logError("null pointer");
        return err_null_ptr;
    }
    if (size == 0) {
        logError("empty WebP buffer");
        return err_invalid_arg;
    }

    const info = zig_webp.probeWithLimit(data.?[0..size], max_dim) catch |err| switch (err) {
        error.DimensionTooLarge => {
            logError("WebP dimension exceeds cap");
            return err_not_supported;
        },
        else => return err_validation_failed,
    };

    out_w.?.* = info.width;
    out_h.?.* = info.height;
    return ok;
}

/// Validate the caller's output geometry against the decoded dimensions.
fn checkOutput(data: [*]const u8, size: usize, out_stride: usize, out_capacity: usize, w: *u32, h: *u32) u16 {
    const info = ra8_webp_get_info(data, size, w, h);
    if (info != ok) return info;

    const min_stride: usize = @as(usize, w.*) * bytes_per_px;
    if (out_stride < min_stride or @as(usize, h.*) * out_stride > out_capacity) {
        logError("output buffer too small");
        return err_range_check_failed;
    }
    if (out_stride > std.math.maxInt(c_int)) {
        logError("output stride exceeds INT_MAX");
        return err_range_check_failed;
    }
    return ok;
}

/// Decode a WebP into a caller-owned RGBA8888 buffer, heap-free.
pub export fn ra8_webp_decode_rgba(
    data: ?[*]const u8,
    size: usize,
    arena_ptr: ?*arena.Scratch,
    out_rgba: ?[*]u8,
    out_stride: usize,
    out_capacity: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) u16 {
    if (data == null or arena_ptr == null or out_rgba == null) {
        logError("null pointer");
        return err_null_ptr;
    }

    var w: u32 = 0;
    var h: u32 = 0;
    const validated = checkOutput(data.?, size, out_stride, out_capacity, &w, &h);
    if (validated != ok) return validated;

    const slot = arena_ptr.?;
    arena.ra8_webp_arena_bind(slot);
    defer arena.ra8_webp_arena_unbind();

    const base = slot.base orelse return err_validation_failed;
    if (slot.cap == 0) return err_validation_failed;

    var scratch = zig_webp.ScratchArena.init(base[0..slot.cap]);
    const info = zig_webp.decodeRgba(
        data.?[0..size],
        &scratch,
        out_rgba.?[0..out_capacity],
        out_stride,
        .{ .max_dim = max_dim },
    ) catch |err| {
        slot.offset = scratch.offset;
        slot.live = 0;
        if (scratch.high_water > slot.high_water) slot.high_water = scratch.high_water;
        return switch (err) {
            error.DimensionTooLarge, error.UnsupportedAnimation => err_not_supported,
            error.OutputBufferTooSmall, error.InvalidStride => err_range_check_failed,
            else => err_validation_failed,
        };
    };

    slot.offset = scratch.offset;
    slot.live = 0;
    if (scratch.high_water > slot.high_water) slot.high_water = scratch.high_water;

    if (out_w) |p| p.* = info.width;
    if (out_h) |p| p.* = info.height;
    return ok;
}

comptime {
    // Pull the imgdec adapter's exports into the library archive.
    _ = imgdec.ra8_webp_imgdec_bind;
}
