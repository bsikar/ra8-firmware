//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap WebP (VP8 / VP8L) decode facade over the first-party Zig WebP
//! decoder (`apps/shared_libs/fw_webp`, RA8FW-1591). Every C/Zig consumer
//! reaches WebP through the `ra8_err_t` C ABI here with caller-owned scratch.

const std = @import("std");
const fw_core = @import("fw_core");
pub const core = @import("core");
pub const arena = @import("ra8_webp_arena.zig");
pub const fixture = @import("webp_fixture.zig");
const imgdec = @import("fw_webp_imgdec.zig");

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
    fw_core.log.emitError(webp_tag, message);
}

/// Read a WebP header's pixel dimensions without decoding the body.
pub export fn fw_webp_get_info(data: ?[*]const u8, size: usize, out_w: ?*u32, out_h: ?*u32) callconv(.c) u16 {
    const src = data orelse {
        logError("null pointer");
        return err_null_ptr;
    };
    const w_out = out_w orelse {
        logError("null pointer");
        return err_null_ptr;
    };
    const h_out = out_h orelse {
        logError("null pointer");
        return err_null_ptr;
    };
    if (size == 0) {
        logError("empty WebP buffer");
        return err_invalid_arg;
    }

    const info = core.probeWithLimit(src[0..size], max_dim) catch |err| switch (err) {
        error.DimensionTooLarge => {
            logError("WebP dimension exceeds cap");
            return err_not_supported;
        },
        else => return err_validation_failed,
    };

    w_out.* = info.width;
    h_out.* = info.height;
    return ok;
}

/// Validate the caller's output geometry against the decoded dimensions.
fn checkOutput(data: [*]const u8, size: usize, out_stride: usize, out_capacity: usize, w: *u32, h: *u32) u16 {
    const info = fw_webp_get_info(data, size, w, h);
    if (info != ok) return info;

    if (out_stride > std.math.maxInt(c_int)) {
        logError("output stride exceeds INT_MAX");
        return err_range_check_failed;
    }
    const min_stride = std.math.mul(usize, @as(usize, w.*), bytes_per_px) catch {
        logError("output buffer size overflows");
        return err_range_check_failed;
    };
    const needed = std.math.mul(usize, @as(usize, h.*), out_stride) catch {
        logError("output buffer size overflows");
        return err_range_check_failed;
    };
    if (out_stride < min_stride or needed > out_capacity) {
        logError("output buffer too small");
        return err_range_check_failed;
    }
    return ok;
}

/// Decode a WebP into a caller-owned RGBA8888 buffer, heap-free.
pub export fn fw_webp_decode_rgba(
    data: ?[*]const u8,
    size: usize,
    arena_ptr: ?*arena.Scratch,
    out_rgba: ?[*]u8,
    out_stride: usize,
    out_capacity: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) u16 {
    const src = data orelse {
        logError("null pointer");
        return err_null_ptr;
    };
    const slot = arena_ptr orelse {
        logError("null pointer");
        return err_null_ptr;
    };
    const dst = out_rgba orelse {
        logError("null pointer");
        return err_null_ptr;
    };

    var w: u32 = 0;
    var h: u32 = 0;
    const validated = checkOutput(src, size, out_stride, out_capacity, &w, &h);
    if (validated != ok) return validated;

    arena.ra8_webp_arena_bind(slot);
    defer arena.ra8_webp_arena_unbind();

    const base = slot.base orelse return err_validation_failed;
    if (slot.cap == 0) return err_validation_failed;

    var scratch = core.ScratchArena.init(base[0..slot.cap]);
    const info = core.decodeRgba(
        src[0..size],
        &scratch,
        dst[0..out_capacity],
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
    _ = imgdec.fw_webp_imgdec_bind;
}

const testing = std.testing;

test "getInfo reads lossless dimensions" {
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(ok, fw_webp_get_info(&fixture.lossless, fixture.lossless.len, &w, &h));
    try testing.expectEqual(@as(u32, fixture.lossless_w), w);
    try testing.expectEqual(@as(u32, fixture.lossless_h), h);
}

test "getInfo reads lossy dimensions" {
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(ok, fw_webp_get_info(&fixture.lossy, fixture.lossy.len, &w, &h));
    try testing.expectEqual(@as(u32, fixture.lossless_w), w);
    try testing.expectEqual(@as(u32, fixture.lossless_h), h);
}

test "getInfo rejects null and empty" {
    var w: u32 = 0;
    var h: u32 = 0;
    try testing.expectEqual(err_null_ptr, fw_webp_get_info(null, 1, &w, &h));
    try testing.expectEqual(err_null_ptr, fw_webp_get_info(&fixture.lossless, fixture.lossless.len, null, &h));
    try testing.expectEqual(err_invalid_arg, fw_webp_get_info(&fixture.lossless, 0, &w, &h));
}

test "getInfo rejects a non-WebP buffer" {
    var w: u32 = 0;
    var h: u32 = 0;
    const not_webp = [_]u8{ 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B };
    try testing.expectEqual(err_validation_failed, fw_webp_get_info(&not_webp, not_webp.len, &w, &h));
}

test "getInfo refuses a dimension past the facade cap" {
    var w: u32 = 0;
    var h: u32 = 0;
    const oversized = oversizedHeader(8193, 2);
    try testing.expectEqual(err_not_supported, fw_webp_get_info(&oversized, oversized.len, &w, &h));
}

test "decode fills the buffer exactly on a lossless image" {
    const stride: usize = fixture.lossless_w * bytes_per_px;
    const cap: usize = fixture.lossless_h * stride;
    var pixels: [cap]u8 = undefined;
    @memset(&pixels, 0xAA);
    var w: u32 = 0;
    var h: u32 = 0;
    var scratch = arenaScratch();
    try testing.expectEqual(ok, fw_webp_decode_rgba(
        &fixture.lossless,
        fixture.lossless.len,
        &scratch,
        &pixels,
        stride,
        cap,
        &w,
        &h,
    ));
    try testing.expectEqual(@as(u32, fixture.lossless_w), w);
    try testing.expectEqual(@as(u32, fixture.lossless_h), h);
    try testing.expectEqualSlices(u8, &fixture.lossless_expected_rgba, &pixels);
    try testing.expect(scratch.offset == 0 and scratch.live == 0);
    try testing.expect(scratch.high_water > 0);
}

test "decode reports out_w and out_h as optional" {
    const stride: usize = fixture.lossless_w * bytes_per_px;
    const cap: usize = fixture.lossless_h * stride;
    var pixels: [cap]u8 = undefined;
    var scratch = arenaScratch();
    try testing.expectEqual(ok, fw_webp_decode_rgba(
        &fixture.lossy,
        fixture.lossy.len,
        &scratch,
        &pixels,
        stride,
        cap,
        null,
        null,
    ));
}

test "decode refuses a too-small stride or capacity" {
    const stride: usize = fixture.lossless_w * bytes_per_px;
    var pixels: [fixture.lossless_h * stride]u8 = undefined;
    var scratch = arenaScratch();
    try testing.expectEqual(err_range_check_failed, fw_webp_decode_rgba(
        &fixture.lossless,
        fixture.lossless.len,
        &scratch,
        &pixels,
        stride - 1,
        pixels.len,
        null,
        null,
    ));
    try testing.expectEqual(err_range_check_failed, fw_webp_decode_rgba(
        &fixture.lossless,
        fixture.lossless.len,
        &scratch,
        &pixels,
        stride,
        pixels.len - 1,
        null,
        null,
    ));
}

test "decode refuses null arguments" {
    var pixels: [64]u8 = undefined;
    var scratch = arenaScratch();
    try testing.expectEqual(err_null_ptr, fw_webp_decode_rgba(null, 1, &scratch, &pixels, 16, 64, null, null));
    try testing.expectEqual(err_null_ptr, fw_webp_decode_rgba(&fixture.lossless, fixture.lossless.len, null, &pixels, 16, 64, null, null));
    try testing.expectEqual(err_null_ptr, fw_webp_decode_rgba(&fixture.lossless, fixture.lossless.len, &scratch, null, 16, 64, null, null));
    const stride: usize = fixture.lossless_w * bytes_per_px;
    const cap: usize = fixture.lossless_h * stride;
    var full_pixels: [cap]u8 = undefined;
    var bad_arena = arena.Scratch{ .base = null, .cap = 64 };
    try testing.expectEqual(err_validation_failed, fw_webp_decode_rgba(&fixture.lossless, fixture.lossless.len, &bad_arena, &full_pixels, stride, cap, null, null));
    var zero_arena = arena.Scratch{ .base = &decode_storage, .cap = 0 };
    try testing.expectEqual(err_validation_failed, fw_webp_decode_rgba(&fixture.lossless, fixture.lossless.len, &zero_arena, &full_pixels, stride, cap, null, null));
}

test "decode refuses a corrupt body" {
    var corrupt: [fixture.lossless.len]u8 = fixture.lossless;
    corrupt[corrupt.len - 4] ^= 0xFF;
    const stride: usize = fixture.lossless_w * bytes_per_px;
    var pixels: [fixture.lossless_h * stride]u8 = undefined;
    var scratch = arenaScratch();
    try testing.expectEqual(err_validation_failed, fw_webp_decode_rgba(
        &corrupt,
        corrupt.len,
        &scratch,
        &pixels,
        stride,
        pixels.len,
        null,
        null,
    ));
}

test "arena hooks refuse when unbound and drain when freed" {
    var storage: [256]u8 align(16) = undefined;
    var scratch = arena.Scratch{ .base = &storage, .cap = storage.len };
    arena.ra8_webp_arena_unbind();
    try testing.expect(arena.ra8_webp_arena_malloc(16) == null);

    arena.ra8_webp_arena_bind(&scratch);
    const block = arena.ra8_webp_arena_malloc(16) orelse return error.TestUnexpectedResult;
    try testing.expect(@intFromPtr(block) % 16 == 0);
    const zeroed = arena.ra8_webp_arena_calloc(4, 8) orelse return error.TestUnexpectedResult;
    const zero_bytes: [*]const u8 = @ptrCast(zeroed);
    for (0..32) |i| try testing.expectEqual(@as(u8, 0), zero_bytes[i]);
    arena.ra8_webp_arena_free(block);
    arena.ra8_webp_arena_free(zeroed);
    try testing.expectEqual(@as(usize, 0), scratch.live);
    try testing.expectEqual(@as(usize, 0), scratch.offset);
    arena.ra8_webp_arena_unbind();
}

test "arena bind resets a dirty arena and refuses an unusable descriptor" {
    var storage: [256]u8 align(16) = undefined;
    var dirty = arena.Scratch{ .base = &storage, .cap = storage.len };
    dirty.offset = 128;
    dirty.live = 1;
    arena.ra8_webp_arena_bind(&dirty);
    try testing.expectEqual(@as(usize, 0), dirty.offset);
    try testing.expectEqual(@as(usize, 0), dirty.live);
    arena.ra8_webp_arena_unbind();

    var unusable = arena.Scratch{ .base = null, .cap = 0 };
    arena.ra8_webp_arena_bind(&unusable);
    try testing.expect(arena.ra8_webp_arena_malloc(16) == null);
    arena.ra8_webp_arena_unbind();
}

/// Caller-shaped arena over a file-scope 64 KiB store (never a local's
/// address; the tests drain it after every decode).
var decode_storage: [64 * 1024]u8 align(16) = undefined;

fn arenaScratch() arena.Scratch {
    return .{ .base = &decode_storage, .cap = decode_storage.len };
}

/// A minimal RIFF/WEBP/VP8L container whose declared dimensions are `w` x `h`
/// (encoded as width-1 / height-1), enough to parse but never decode: the
/// facade's cap sits below libwebp's WEBP_MAX_DIMENSION, so get_info returns
/// not_supported instead of validation_failed for it.
fn oversizedHeader(w: u32, h: u32) [25]u8 {
    var out: [25]u8 = undefined;
    @memcpy(out[0..4], "RIFF");
    std.mem.writeInt(u32, out[4..8], 17, .little);
    @memcpy(out[8..12], "WEBP");
    @memcpy(out[12..16], "VP8L");
    std.mem.writeInt(u32, out[16..20], 5, .little);
    const dims: u32 = (w - 1) | ((h - 1) << 14);
    out[20] = 0x2F;
    std.mem.writeInt(u32, out[21..25], dims, .little);
    return out;
}
