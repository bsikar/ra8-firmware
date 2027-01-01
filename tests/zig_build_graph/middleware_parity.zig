//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig middleware dependency resolution and link-option invariants.

const std = @import("std");
const middleware = @import("build_graph").middleware;

test "middleware resolve expands requires once in dependency order" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const mws = middleware.resolve(a, &.{ "ra8_usb_core", "ra8_tcpip", "fw_tls" });
    try std.testing.expectEqual(@as(usize, 4), mws.len);
    try std.testing.expectEqualStrings("fw_rtos", mws[0].name);
    try std.testing.expectEqualStrings("ra8_usb_core", mws[1].name);
    try std.testing.expectEqualStrings("ra8_tcpip", mws[2].name);
    try std.testing.expectEqualStrings("fw_tls", mws[3].name);

    const defs = middleware.appDefines(a, mws);
    try std.testing.expectEqual(@as(usize, 0), defs.len);
}

test "all known pure-Zig middleware records are discoverable via find" {
    for ([_][]const u8{ "fw_rtos", "ra8_usb_core", "ra8_wear_level_standalone", "ra8_wear_level", "ra8_tcpip", "fw_tls", "ra8_c6proto", "ra8_ble_host" }) |name| {
        const mw = middleware.find(name) orelse return error.MissingMiddleware;
        try std.testing.expectEqualStrings(name, mw.name);
    }
    try std.testing.expect(middleware.find("nonexistent") == null);
}
