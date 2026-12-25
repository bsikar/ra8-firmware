//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `fw_ov5640` (zero `export fn` emissions).

pub const core = @import("internal/root.zig");
pub const JpegStatus = core.JpegStatus;

pub const abi = struct {
    pub extern fn fw_ov5640_probe(dev: ?*anyopaque, out_id: ?*u16) callconv(.c) u16;
    pub extern fn fw_ov5640_configure(dev: ?*anyopaque, mode: u8) callconv(.c) u16;
};

test "fw_ov5640 facade exposes JpegStatus matching internal core" {
    const testing = @import("std").testing;
    try testing.expectEqual(@sizeOf(core.JpegStatus), @sizeOf(JpegStatus));
}
