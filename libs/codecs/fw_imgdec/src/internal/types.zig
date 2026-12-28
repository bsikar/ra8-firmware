//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core value types and vtable contracts for `fw_imgdec`.

const std = @import("std");

/// Backend capability advertisement.
pub const Caps = struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    scratch_bytes: u32 = 0,
    scratch_align: u32 = 0,
    dim_max: u32 = 0,
    streams: bool = false,
};

/// Image decode request descriptor.
pub const Req = struct {
    bytes: ?[*]const u8 = null,
    byte_count: u32 = 0,
    arena: ?*anyopaque = null,
    dst: ?[*]u8 = null,
    dst_bytes: u32 = 0,
    dst_stride: u32 = 0,
    format: u32 = 0,
    want: u32 = 0,
};

/// Decoded image metadata returned by a backend.
pub const Image = struct {
    width_px: u32 = 0,
    height_px: u32 = 0,
    stride: u32 = 0,
    used_bytes: u32 = 0,
    format: u32 = 0,
    pixel: u32 = 0,
    had_alpha: bool = false,
};

/// Probed format and pixel geometry.
pub const Geom = struct {
    format: u32 = 0,
    width_px: u32 = 0,
    height_px: u32 = 0,
};

pub const CapsFn = *const fn (ctx: ?*anyopaque, out: *Caps) u16;
pub const DecodeFn = *const fn (ctx: ?*anyopaque, req: *const Req, out: *Image) u16;

/// Backend vtable.
pub const Iface = struct {
    get_caps: ?CapsFn = null,
    decode: ?DecodeFn = null,
};

/// Caller-allocated bound decoder handle.
pub const Handle = struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
};

/// Format identity strings (extension and MIME type).
pub const Name = struct {
    format: u32 = 0,
    ext: ?[*:0]const u8 = null,
    mime: ?[*:0]const u8 = null,
};

/// Caller-allocated bump scratch arena.
pub const Scratch = struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

/// Maximum number of decoders registered in a single `Mux`.
pub const mux_max: u32 = 4;

/// Multiplexed set of bound decoder handles.
pub const Mux = struct {
    members: [mux_max]Handle = @splat(.{}),
    count: u32 = 0,
};

test "default record values are zeroed" {
    const caps = Caps{};
    try std.testing.expectEqual(@as(u32, 0), caps.formats);
    try std.testing.expect(!caps.streams);
    const req = Req{};
    try std.testing.expect(req.bytes == null);
    try std.testing.expect(req.dst == null);
    const img = Image{};
    try std.testing.expectEqual(@as(u32, 0), img.width_px);
    try std.testing.expect(!img.had_alpha);
    const geom = Geom{};
    try std.testing.expectEqual(@as(u32, 0), geom.format);
    const handle = Handle{};
    try std.testing.expect(handle.iface == null);
    const scratch = Scratch{};
    try std.testing.expectEqual(@as(usize, 0), scratch.high_water);
    const mux = Mux{};
    try std.testing.expectEqual(@as(u32, 0), mux.count);
}
