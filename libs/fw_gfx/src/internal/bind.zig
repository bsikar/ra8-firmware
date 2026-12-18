//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The lifecycle half of `fw_gfx`: turning a bind request into either an
//! error code or a fully populated framebuffer binding, and collapsing that
//! binding again on teardown. Pure in both directions, so the module state
//! object itself is only ever assigned at the membrane in
//! `../fw_gfx_abi.zig`.
//!
//! Two bind forms exist. The positional one assumes a densely packed buffer,
//! which is what every caller before RA8FW-304 had; the surface one carries the row
//! pitch, so a backend that padded its rows hands the binding over intact.
//! Both produce the same `core.State`, and a packed surface is bit-for-bit
//! what the positional form gives.

const std = @import("std");

/// The pure core, re-exported so a test module reaching this file also reaches
/// the error codes and the state layout without importing `root.zig` twice.
pub const core = @import("root.zig");

/// `fw_gfx_surface_t` from `inc/fw_gfx.h`: the four positional values plus
/// the row pitch. Read through a caller pointer, so the layout is ABI.
pub const Surface = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: u8 = core.format.rgb565,
};

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@offsetOf(Surface, "pixels") == 0);
    std.debug.assert(@offsetOf(Surface, "w") == ptr);
    std.debug.assert(@offsetOf(Surface, "h") == ptr + 2);
    std.debug.assert(@offsetOf(Surface, "stride_bytes") == ptr + 4);
    std.debug.assert(@offsetOf(Surface, "fmt") == ptr + 8);
}

/// One densely packed row of `w` pixels in `fmt`, in bytes.
pub fn packedRow(w: u16, fmt: u8) u32 {
    return @as(u32, w) * @as(u32, core.bppOf(fmt));
}

/// Whether an edge length is one this library binds.
fn dimOk(v: u16) bool {
    return (v >= core.dim.min) and (v <= core.dim.max);
}

/// Status of a positional bind request: `ok` or the code to return.
pub fn checkDims(w: u16, h: u16, fmt: u8) u16 {
    if (!dimOk(w) or !dimOk(h)) return core.err.invalid_arg;
    if (!core.formatOk(fmt)) return core.err.invalid_arg;
    return core.err.ok;
}

/// Status of a surface bind request: the positional checks plus the pitch.
///
/// A pitch narrower than one packed row cannot describe any real buffer, since
/// row `y + 1` would start inside row `y`. A wider pitch is padding and is
/// honoured as given.
pub fn checkSurface(s: Surface) u16 {
    const status = checkDims(s.w, s.h, s.fmt);
    if (status != core.err.ok) return status;
    if (s.stride_bytes < packedRow(s.w, s.fmt)) return core.err.invalid_arg;
    return core.err.ok;
}

/// The binding a successful bind installs: clip defaults to the whole buffer.
pub fn bound(fb: [*]u8, w: u16, h: u16, fmt: u8, pitch: u32) core.State {
    return .{
        .fb = fb,
        .width = w,
        .height = h,
        .pitch = pitch,
        .format = fmt,
        .bpp = core.bppOf(fmt),
        .initialized = true,
        .clip_x0 = 0,
        .clip_y0 = 0,
        .clip_x1 = @intCast(w),
        .clip_y1 = @intCast(h),
    };
}

/// The binding teardown leaves behind. The framebuffer belongs to the caller,
/// so nothing is released beyond the binding itself: the pointer is dropped so
/// no later draw call can reach a buffer the caller has retired, and the clip
/// collapses to empty. The format is deliberately left as it was, which is
/// what the C did.
pub fn released(current: core.State) core.State {
    return .{ .format = current.format };
}

// --- tests ---

const bind = @This();

test "packedRow multiplies the edge by the format's bytes per pixel" {
    try std.testing.expectEqual(@as(u32, 200), bind.packedRow(100, core.format.rgb565));
    try std.testing.expectEqual(@as(u32, 300), bind.packedRow(100, core.format.rgb888));
    try std.testing.expectEqual(@as(u32, 400), bind.packedRow(100, core.format.argb8888));
}

test "packedRow holds at the widest edge without truncating" {
    try std.testing.expectEqual(
        @as(u32, 4096 * 4),
        bind.packedRow(core.dim.max, core.format.argb8888),
    );
}

test "dimOk accepts the closed range and nothing outside it" {
    try std.testing.expect(bind.dimOk(core.dim.min));
    try std.testing.expect(bind.dimOk(core.dim.max));
    try std.testing.expect(bind.dimOk(320));
    try std.testing.expect(!bind.dimOk(0));
    try std.testing.expect(!bind.dimOk(core.dim.max + 1));
}

test "checkDims passes a supported format inside the range" {
    try std.testing.expectEqual(core.err.ok, bind.checkDims(320, 240, core.format.rgb565));
    try std.testing.expectEqual(core.err.ok, bind.checkDims(1, 1, core.format.argb8888));
}

test "checkDims rejects a zero or oversized edge" {
    try std.testing.expectEqual(
        core.err.invalid_arg,
        bind.checkDims(0, 240, core.format.rgb565),
    );
    try std.testing.expectEqual(
        core.err.invalid_arg,
        bind.checkDims(320, 0, core.format.rgb565),
    );
    try std.testing.expectEqual(
        core.err.invalid_arg,
        bind.checkDims(core.dim.max + 1, 240, core.format.rgb565),
    );
    try std.testing.expectEqual(
        core.err.invalid_arg,
        bind.checkDims(320, core.dim.max + 1, core.format.rgb565),
    );
}

test "checkDims rejects a format this library does not render" {
    try std.testing.expectEqual(core.err.invalid_arg, bind.checkDims(320, 240, 0));
    try std.testing.expectEqual(core.err.invalid_arg, bind.checkDims(320, 240, 1));
    try std.testing.expectEqual(core.err.invalid_arg, bind.checkDims(320, 240, 5));
}

test "checkSurface accepts a densely packed descriptor" {
    const s: bind.Surface = .{
        .pixels = null,
        .w = 100,
        .h = 50,
        .stride_bytes = 200,
        .fmt = core.format.rgb565,
    };
    try std.testing.expectEqual(core.err.ok, bind.checkSurface(s));
}

test "checkSurface honours a padded row as given" {
    const s: bind.Surface = .{
        .pixels = null,
        .w = 100,
        .h = 50,
        .stride_bytes = 256,
        .fmt = core.format.rgb565,
    };
    try std.testing.expectEqual(core.err.ok, bind.checkSurface(s));
}

test "checkSurface rejects a pitch narrower than one packed row" {
    const s: bind.Surface = .{
        .pixels = null,
        .w = 100,
        .h = 50,
        .stride_bytes = 199,
        .fmt = core.format.rgb565,
    };
    try std.testing.expectEqual(core.err.invalid_arg, bind.checkSurface(s));
}

test "checkSurface reports the dimension error before looking at the pitch" {
    const s: bind.Surface = .{
        .pixels = null,
        .w = 0,
        .h = 50,
        .stride_bytes = 0,
        .fmt = core.format.rgb565,
    };
    try std.testing.expectEqual(core.err.invalid_arg, bind.checkSurface(s));
}

test "bound_state populates the whole binding and defaults the clip to the buffer" {
    var pixels: [64]u8 = undefined;
    const state = bind.bound(&pixels, 8, 4, core.format.rgb565, 16);
    try std.testing.expect(state.fb != null);
    try std.testing.expectEqual(@as(u16, 8), state.width);
    try std.testing.expectEqual(@as(u16, 4), state.height);
    try std.testing.expectEqual(@as(u32, 16), state.pitch);
    try std.testing.expectEqual(core.format.rgb565, state.format);
    try std.testing.expectEqual(@as(u8, 2), state.bpp);
    try std.testing.expect(state.initialized);
    try std.testing.expectEqual(@as(i32, 0), state.clip_x0);
    try std.testing.expectEqual(@as(i32, 0), state.clip_y0);
    try std.testing.expectEqual(@as(i32, 8), state.clip_x1);
    try std.testing.expectEqual(@as(i32, 4), state.clip_y1);
}

test "bound_state keeps a padded pitch instead of recomputing width times bpp" {
    var pixels: [512]u8 = undefined;
    const state = bind.bound(&pixels, 8, 4, core.format.argb8888, 64);
    try std.testing.expectEqual(@as(u32, 64), state.pitch);
    try std.testing.expectEqual(@as(u8, 4), state.bpp);
}

test "bound_state sizes bpp from the format for every supported format" {
    var pixels: [16]u8 = undefined;
    try std.testing.expectEqual(
        @as(u8, 3),
        bind.bound(&pixels, 2, 2, core.format.rgb888, 6).bpp,
    );
    try std.testing.expectEqual(
        @as(u8, 4),
        bind.bound(&pixels, 2, 2, core.format.argb8888, 8).bpp,
    );
}

test "released drops the pointer, zeroes the geometry and empties the clip" {
    var pixels: [64]u8 = undefined;
    const state = bind.released(bind.bound(&pixels, 8, 4, core.format.argb8888, 32));
    try std.testing.expect(state.fb == null);
    try std.testing.expectEqual(@as(u16, 0), state.width);
    try std.testing.expectEqual(@as(u16, 0), state.height);
    try std.testing.expectEqual(@as(u32, 0), state.pitch);
    try std.testing.expectEqual(@as(u8, 0), state.bpp);
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(i32, 0), state.clip_x1);
    try std.testing.expectEqual(@as(i32, 0), state.clip_y1);
}

test "released leaves the format as it was, the way the C did" {
    var pixels: [64]u8 = undefined;
    const bound_state = bind.bound(&pixels, 8, 4, core.format.argb8888, 32);
    try std.testing.expectEqual(core.format.argb8888, bind.released(bound_state).format);
}

test "a packed surface binds to exactly what the positional form gives" {
    var pixels: [400]u8 = undefined;
    const positional = bind.bound(
        &pixels,
        10,
        10,
        core.format.rgb565,
        bind.packedRow(10, core.format.rgb565),
    );
    const s: bind.Surface = .{
        .pixels = &pixels,
        .w = 10,
        .h = 10,
        .stride_bytes = 20,
        .fmt = core.format.rgb565,
    };
    try std.testing.expectEqual(core.err.ok, bind.checkSurface(s));
    const surface = bind.bound(&pixels, s.w, s.h, s.fmt, s.stride_bytes);
    try std.testing.expectEqual(positional.pitch, surface.pitch);
    try std.testing.expectEqual(positional.bpp, surface.bpp);
    try std.testing.expectEqual(positional.clip_x1, surface.clip_x1);
    try std.testing.expectEqual(positional.clip_y1, surface.clip_y1);
}
