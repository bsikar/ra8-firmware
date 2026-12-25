//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `fw_imgdec` backend's own decisions, with no ABI and no codec call in
//! sight: the frame-size ceiling and whether a caller's destination can take
//! the surface. Both are pure functions of numbers the membrane has already
//! read, which is what makes every branch host-testable without a JPEG.

/// Numbers this backend publishes about itself.
pub const limits = struct {
    /// Bytes per pixel `fw_jpeg_sw_decode` writes (packed RGB888).
    pub const bytes_per_pixel: u32 = 3;
    /// Widest and tallest frame admitted, the `fw_imgdec` fabric's ceiling.
    pub const dim_max: u32 = 16384;
};

comptime {
    // The destination size is computed in 32 bits, so the largest frame this
    // backend admits must fit there with its three bytes per pixel.
    const widest: u64 = limits.dim_max;
    if (widest * widest * limits.bytes_per_pixel > @as(u64, 0xFFFF_FFFF)) {
        @compileError("a dim_max frame must not overflow a 32-bit byte count");
    }
}

/// Why a destination was refused, or that it was accepted.
pub const Destination = enum {
    /// Packed and large enough.
    ok,
    /// Too small for the surface, or a stride under one packed row.
    too_small,
    /// A stride wider than one packed row: the codec cannot pad.
    padded,
};

/// Bytes one packed row of a `width`-pixel frame occupies.
pub fn rowStride(width: u16) u32 {
    return @as(u32, width) * limits.bytes_per_pixel;
}

/// Bytes the whole packed surface of a `width` x `height` frame occupies.
pub fn surfaceBytes(width: u16, height: u16) u32 {
    return rowStride(width) * @as(u32, height);
}

/// Whether a declared frame is inside the advertised `dim_max`.
pub fn withinDimMax(width: u16, height: u16) bool {
    return @as(u32, width) <= limits.dim_max and @as(u32, height) <= limits.dim_max;
}

/// Decide whether a request's destination can take the surface.
///
/// Two refusals, and they are different failures. A stride narrower than one
/// packed row is a destination too small to describe the surface at all. A
/// stride *wider* than one packed row is a padded destination, and the codec
/// has no stride parameter: it writes rows back to back. Honouring that is
/// impossible, so it is refused rather than silently ignored, which would
/// leave a caller's padded surface holding a sheared image.
///
/// A `dst_stride` of zero means tightly packed and asks nothing of the codec.
pub fn destination(dst_stride: u32, dst_bytes: u32, stride: u32, need: u32) Destination {
    if (dst_stride != 0) {
        if (dst_stride < stride) return .too_small;
        if (dst_stride > stride) return .padded;
    }
    if (dst_bytes < need) return .too_small;
    return .ok;
}

const std = @import("std");

test "row stride and surface bytes are packed RGB888" {
    try std.testing.expectEqual(@as(u32, 3), rowStride(1));
    try std.testing.expectEqual(@as(u32, 48), rowStride(16));
    try std.testing.expectEqual(@as(u32, 0), rowStride(0));
    try std.testing.expectEqual(@as(u32, 768), surfaceBytes(16, 16));
    try std.testing.expectEqual(@as(u32, 0), surfaceBytes(16, 0));
}

test "dim_max admits the ceiling and refuses one past it" {
    const ceiling: u16 = @intCast(limits.dim_max);
    try std.testing.expect(withinDimMax(1, 1));
    try std.testing.expect(withinDimMax(ceiling, ceiling));
    try std.testing.expect(!withinDimMax(ceiling + 1, 1));
    try std.testing.expect(!withinDimMax(1, ceiling + 1));
    try std.testing.expect(!withinDimMax(ceiling + 1, ceiling + 1));
}

test "a zero stride means packed and asks nothing of the codec" {
    const stride = rowStride(16);
    const need = surfaceBytes(16, 16);
    try std.testing.expectEqual(Destination.ok, destination(0, need, stride, need));
    try std.testing.expectEqual(
        Destination.ok,
        destination(0, need + 4096, stride, need),
    );
}

test "a destination smaller than the surface is refused as too small" {
    const stride = rowStride(16);
    const need = surfaceBytes(16, 16);
    try std.testing.expectEqual(
        Destination.too_small,
        destination(0, need - 1, stride, need),
    );
    try std.testing.expectEqual(Destination.too_small, destination(0, 0, stride, need));
}

test "a stride under one packed row is too small, not padded" {
    const stride = rowStride(16);
    const need = surfaceBytes(16, 16);
    try std.testing.expectEqual(
        Destination.too_small,
        destination(stride - 1, need, stride, need),
    );
    try std.testing.expectEqual(
        Destination.too_small,
        destination(1, need, stride, need),
    );
}

test "a stride over one packed row is the padded refusal, kept distinct" {
    const stride = rowStride(16);
    const need = surfaceBytes(16, 16);
    try std.testing.expectEqual(
        Destination.padded,
        destination(stride + 1, need, stride, need),
    );
    // Padding is decided before capacity, so a huge padded destination is
    // still the padded refusal rather than an accept.
    try std.testing.expectEqual(
        Destination.padded,
        destination(stride * 2, need * 4, stride, need),
    );
}

test "an exact matching stride is accepted" {
    const stride = rowStride(640);
    const need = surfaceBytes(640, 480);
    try std.testing.expectEqual(Destination.ok, destination(stride, need, stride, need));
    // ... and the same stride with a short buffer is still too small.
    try std.testing.expectEqual(
        Destination.too_small,
        destination(stride, need - 1, stride, need),
    );
}

test "a dim_max square surface fits a 32-bit byte count" {
    const ceiling: u16 = @intCast(limits.dim_max);
    const need = surfaceBytes(ceiling, ceiling);
    try std.testing.expectEqual(@as(u32, 16384 * 16384 * 3), need);
    try std.testing.expectEqual(Destination.ok, destination(0, need, rowStride(ceiling), need));
}
