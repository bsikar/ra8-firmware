//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for per-app selection filters and pure-Zig middleware records.

const std = @import("std");
const graph = @import("build_graph");
const cross_image = graph.cross_image;
const mw = graph.middleware;

test "selectCrossApps returns all apps when unfiltered and narrows to one when filtered" {
    const allocator = std.testing.allocator;

    const all = cross_image.selectCrossApps(allocator, null);
    try std.testing.expectEqual(graph.cross_apps.len, all.len);

    const single = cross_image.selectCrossApps(allocator, "blink_hal");
    defer allocator.free(single);
    try std.testing.expectEqual(@as(usize, 1), single.len);
    try std.testing.expectEqualStrings("blink_hal", single[0].name);

    const zig_only = cross_image.selectCrossApps(allocator, "mod_manager_m85");
    defer allocator.free(zig_only);
    try std.testing.expectEqual(@as(usize, 1), zig_only.len);
    try std.testing.expectEqualStrings("mod_manager_m85", zig_only[0].name);

    const empty = cross_image.selectCrossApps(allocator, "no_such_app");
    defer allocator.free(empty);
    try std.testing.expectEqual(@as(usize, 0), empty.len);
}

test "levelx_standalone exports LX_STANDALONE_ENABLE without fw_rtos or legacy archives" {
    const record = mw.find("levelx_standalone") orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(usize, 0), record.requires.len);
    try std.testing.expectEqual(@as(usize, 0), record.zig_archives.len);
}

test "levelx and netxduo require fw_rtos and carry zero legacy archive shims" {
    const lx = mw.find("levelx") orelse return error.TestUnexpectedResult;
    try std.testing.expectEqualStrings("fw_rtos", lx.requires[0]);
    try std.testing.expectEqual(@as(usize, 0), lx.zig_sources.len);
    try std.testing.expectEqual(@as(usize, 0), lx.zig_archives.len);

    const nx = mw.find("netxduo") orelse return error.TestUnexpectedResult;
    try std.testing.expectEqualStrings("fw_rtos", nx.requires[0]);
    try std.testing.expectEqual(@as(usize, 0), nx.app_sources.len);
    try std.testing.expectEqual(@as(usize, 0), nx.zig_archives.len);
}
