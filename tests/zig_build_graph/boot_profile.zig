//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig boot profile and SoC default boot-unit resolution tests.

const std = @import("std");
const graph = @import("build_graph");
const sources = graph.cross_sources;
const app_table = sources.app_table;

fn appNamed(name: []const u8) app_table.CrossApp {
    for (app_table.cross_apps) |app| {
        if (std.mem.eql(u8, app.name, name)) return app;
    }
    @panic("no such app");
}

test "tz_nsc_cgc_usb names the ns_usb_handoff boot profile" {
    const app = appNamed("tz_nsc_cgc_usb");
    try std.testing.expectEqualStrings("ns_usb_handoff", app.boot_profile.?);
}

test "a profile resolves to the board's Zig profile directory" {
    const app = appNamed("tz_nsc_cgc_usb");
    const path = sources.profileBootZigPath(std.testing.allocator, app, "trustzone_init").?;
    defer std.testing.allocator.free(path);
    try std.testing.expectEqualStrings(
        "libs/boards/ra8_board_ek_ra8d2/src/boot/ns_usb_handoff/trustzone_init.zig",
        path,
    );
}

test "tz_nsc_cgc_usb carries the NS memory map flag" {
    try std.testing.expect(appNamed("tz_nsc_cgc_usb").local.ns_memory_map);
}

test "an app with no profile has no profile boot path" {
    const app = appNamed("rtos_stkof");
    try std.testing.expectEqual(@as(?[]const u8, null), sources.profileBootZigPath(std.testing.allocator, app, "system_init"));
}

test "EK-RA8D2 and RA8P1 apps share the libs/hal/ra8_hal/src/boot fallback" {
    const allocator = std.testing.allocator;
    const vec = sources.socBootZigPath(allocator, "vector_table");
    defer allocator.free(vec);
    const sys = sources.socBootZigPath(allocator, "system_init");
    defer allocator.free(sys);
    try std.testing.expectEqualStrings("libs/hal/ra8_hal/src/boot/vector_table.zig", vec);
    try std.testing.expectEqualStrings("libs/hal/ra8_hal/src/boot/system_init.zig", sys);
}
