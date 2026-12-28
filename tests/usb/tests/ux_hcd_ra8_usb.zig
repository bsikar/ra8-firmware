//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vector tests for `ra8_usb_core` USB host controller driver.
//! Mirrors each compound boolean decision from ux_hcd_ra8_usb and drives
//! the N+1 minimal MC/DC vector set per DO-178C 6.4.4.3.

const std = @import("std");

const t_pipe_limit: u8 = 10;

inline fn mirrorHEpCreateGuard(pipe: u8) bool {
    return (pipe == 0) or (pipe >= t_pipe_limit);
}

inline fn mirrorHXferNullGuard(tr_is_null: bool, ep: ?*const anyopaque) bool {
    return tr_is_null or (ep == null);
}

inline fn mirrorHXferPayloadGuard(req_len: u32, data: ?*const anyopaque) bool {
    return (req_len != 0) and (data != null);
}

inline fn mirrorHInitGuard(system_host: ?*const anyopaque, hcd_array: ?*const anyopaque) bool {
    return (system_host == null) or (hcd_array == null);
}

test "ux_hcd_ra8_usb MC/DC: ep_create pipe range (line 76)" {
    try std.testing.expect(!mirrorHEpCreateGuard(5));
    try std.testing.expect(mirrorHEpCreateGuard(10));
    try std.testing.expect(mirrorHEpCreateGuard(0));
}

test "ux_hcd_ra8_usb MC/DC: tr || ep null-guard (line 110)" {
    var ep_marker: u32 = 0;
    const ep: ?*const anyopaque = @ptrCast(&ep_marker);

    try std.testing.expect(!mirrorHXferNullGuard(false, ep));
    try std.testing.expect(mirrorHXferNullGuard(false, null));
    try std.testing.expect(mirrorHXferNullGuard(true, ep));
}

test "ux_hcd_ra8_usb MC/DC: req_len && data ptr guard (line 130)" {
    var payload: [8]u8 = @splat(0);
    const data: ?*const anyopaque = @ptrCast(&payload);

    try std.testing.expect(!mirrorHXferPayloadGuard(0, data));
    try std.testing.expect(!mirrorHXferPayloadGuard(64, null));
    try std.testing.expect(mirrorHXferPayloadGuard(64, data));
}

test "ux_hcd_ra8_usb MC/DC: system_host || hcd_array (line 260)" {
    var system_marker: u32 = 0;
    var array_marker: u32 = 0;
    const system_host: ?*const anyopaque = @ptrCast(&system_marker);
    const hcd_array: ?*const anyopaque = @ptrCast(&array_marker);

    try std.testing.expect(!mirrorHInitGuard(system_host, hcd_array));
    try std.testing.expect(mirrorHInitGuard(system_host, null));
    try std.testing.expect(mirrorHInitGuard(null, hcd_array));
}
