//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_zig_usb`: First-party freestanding Zig 0.17.0 USB 2.0 Device & Host stack.

pub const ch9 = @import("core/ch9.zig");
pub const descriptor = @import("core/descriptor.zig");
pub const dcd = @import("hal/dcd.zig");
pub const hcd = @import("hal/hcd.zig");
pub const ra8_hal_adapter = @import("hal/ra8_hal_adapter.zig");

test "ch9 and descriptor smoke" {
    const std = @import("std");
    const setup = ch9.SetupPacket{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @intFromEnum(ch9.StandardRequest.get_descriptor),
        .w_value = (@as(u16, @intFromEnum(ch9.DescriptorType.device)) << 8) | 0,
        .w_index = 0,
        .w_length = 18,
    };
    const raw = setup.encode();
    const decoded = ch9.SetupPacket.decode(&raw);
    try std.testing.expectEqual(setup, decoded);
    try std.testing.expectEqual(ch9.Direction.in, decoded.direction());
    try std.testing.expectEqual(ch9.DescriptorType.device, decoded.descType());
    _ = dcd;
    _ = hcd;
    _ = ra8_hal_adapter;
}
