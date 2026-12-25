//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vector tests for `libs/drivers/ra8_usb_core/src/ux_dcd_ra8_usb.zig`.
//! Mirrors each compound boolean decision from ux_dcd_ra8_usb.c and drives
//! the N+1 minimal MC/DC vector set per DO-178C 6.4.4.3.

const std = @import("std");

const k_test_ux_max_pipes: u8 = 10;

inline fn internalMirrorXferNullGuard(tr_is_null: bool, ep: ?*const anyopaque) bool {
    return tr_is_null or (ep == null);
}

inline fn internalMirrorEp0InGuard(in_len: u32, data: ?*const anyopaque) bool {
    return (in_len != 0) and (data != null);
}

inline fn internalMirrorEpCreateGuard(pipe: u8) bool {
    return (pipe == 0) or (pipe >= k_test_ux_max_pipes);
}

inline fn internalMirrorDispatchSetupGuard(setup: ?*const anyopaque, system_device: ?*const anyopaque) bool {
    return (setup == null) or (system_device == null);
}

inline fn internalMirrorSqmonEdgeGuard(now_sqmon: u16, prev_sqmon: u16) bool {
    return (now_sqmon != 0) and (prev_sqmon == 0);
}

test "ux_dcd_ra8_usb MC/DC: tr || ep null-guard (line 156)" {
    var ep_marker: u32 = 0;
    const ep: ?*const anyopaque = @ptrCast(&ep_marker);

    try std.testing.expect(!internalMirrorXferNullGuard(false, ep));
    try std.testing.expect(internalMirrorXferNullGuard(false, null));
    try std.testing.expect(internalMirrorXferNullGuard(true, ep));
}

test "ux_dcd_ra8_usb MC/DC: in_len && data ptr guard (line 173)" {
    var payload: [8]u8 = @splat(0);
    const data: ?*const anyopaque = @ptrCast(&payload);

    try std.testing.expect(!internalMirrorEp0InGuard(0, data));
    try std.testing.expect(!internalMirrorEp0InGuard(64, null));
    try std.testing.expect(internalMirrorEp0InGuard(64, data));
}

test "ux_dcd_ra8_usb MC/DC: ep_create pipe range (line 215)" {
    try std.testing.expect(!internalMirrorEpCreateGuard(5));
    try std.testing.expect(internalMirrorEpCreateGuard(10));
    try std.testing.expect(internalMirrorEpCreateGuard(0));
}

test "ux_dcd_ra8_usb MC/DC: dispatch_setup null-guard (line 506)" {
    var setup_marker: u32 = 0;
    var system_marker: u32 = 0;
    const setup: ?*const anyopaque = @ptrCast(&setup_marker);
    const system: ?*const anyopaque = @ptrCast(&system_marker);

    try std.testing.expect(!internalMirrorDispatchSetupGuard(setup, system));
    try std.testing.expect(internalMirrorDispatchSetupGuard(setup, null));
    try std.testing.expect(internalMirrorDispatchSetupGuard(null, system));
}

test "ux_dcd_ra8_usb MC/DC: SQMON rising-edge guard (line 1348)" {
    try std.testing.expect(!internalMirrorSqmonEdgeGuard(0, 0));
    try std.testing.expect(!internalMirrorSqmonEdgeGuard(0x40, 0x40));
    try std.testing.expect(internalMirrorSqmonEdgeGuard(0x40, 0));
}
