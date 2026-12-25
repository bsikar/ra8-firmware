//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig middleware dependency resolution and link-option invariants.

const std = @import("std");
const middleware = @import("build_graph").middleware;

test "middleware resolve expands requires once in dependency order" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const mws = middleware.resolve(a, &.{ "usbx", "netxduo", "mbedtls" });
    try std.testing.expectEqual(@as(usize, 4), mws.len);
    try std.testing.expectEqualStrings("fw_rtos", mws[0].name);
    try std.testing.expectEqualStrings("usbx", mws[1].name);
    try std.testing.expectEqualStrings("netxduo", mws[2].name);
    try std.testing.expectEqualStrings("mbedtls", mws[3].name);

    const opts = middleware.appLinkOptions(a, mws);
    try std.testing.expect(opts.len >= 3);
    try std.testing.expectEqualStrings("-Wl,--undefined=_tx_timer_interrupt", opts[0]);
}

test "all known pure-Zig middleware records are discoverable via find" {
    for ([_][]const u8{ "fw_rtos", "usbx", "levelx_standalone", "levelx", "netxduo", "mbedtls", "esp_hosted", "nimble" }) |name| {
        const mw = middleware.find(name) orelse return error.MissingMiddleware;
        try std.testing.expectEqualStrings(name, mw.name);
    }
    try std.testing.expect(middleware.find("nonexistent") == null);
}
