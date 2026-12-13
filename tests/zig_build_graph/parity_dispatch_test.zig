//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for per-app selection filters and LevelX / NetX Duo middleware
//! records in the root Zig build graph.

const std = @import("std");
const graph = @import("build_graph");
const cross_image = graph.cross_image;
const rust_apps = graph.rust_apps;
const mw = graph.middleware;

test "selectCrossApps returns all apps when unfiltered and narrows to one when filtered" {
    const allocator = std.testing.allocator;

    const all = cross_image.selectCrossApps(allocator, null).?;
    try std.testing.expectEqual(graph.cross_apps.len, all.len);

    const single = cross_image.selectCrossApps(allocator, "blink_hal").?;
    defer allocator.free(single);
    try std.testing.expectEqual(@as(usize, 1), single.len);
    try std.testing.expectEqualStrings("blink_hal", single[0].name);

    const zig_only = cross_image.selectCrossApps(allocator, "txm_manager_m85").?;
    defer allocator.free(zig_only);
    try std.testing.expectEqual(@as(usize, 1), zig_only.len);
    try std.testing.expectEqualStrings("txm_manager_m85", zig_only[0].name);

    try std.testing.expect(cross_image.selectCrossApps(allocator, "no_such_app") == null);
}

test "selectRustApps returns all Rust apps when unfiltered and fails closed on unknown names" {
    const allocator = std.testing.allocator;

    const all = rust_apps.selectRustApps(allocator, null).?;
    try std.testing.expectEqual(rust_apps.rust_apps.len, all.len);

    const single = rust_apps.selectRustApps(allocator, "ra8_box_pair_rs").?;
    defer allocator.free(single);
    try std.testing.expectEqual(@as(usize, 1), single.len);
    try std.testing.expectEqualStrings("ra8_box_pair_rs", single[0].cross.name);

    try std.testing.expect(rust_apps.selectRustApps(allocator, "no_such_rust_app") == null);
}

test "levelx_standalone exports LX_STANDALONE_ENABLE without ThreadX" {
    const record = mw.find("levelx_standalone") orelse return error.TestUnexpectedResult;
    try std.testing.expect(record.link_objects);
    try std.testing.expectEqual(@as(usize, 0), record.requires.len);
    try std.testing.expectEqual(@as(usize, 1), record.public_defines.len);
    try std.testing.expectEqualStrings("-DLX_STANDALONE_ENABLE", record.public_defines[0]);
    try std.testing.expect(mw.globSelects(record.soup_c_globs[0], "lx_nor_flash_open.c"));
    try std.testing.expect(!mw.globSelects(record.soup_c_globs[0], "lx_nor_flash_simulator.c"));
    try std.testing.expect(!mw.globSelects(record.soup_c_globs[0], "lx_nand_flash_open.c"));
}

test "levelx and netxduo require threadx and export their port shims onto the app" {
    const lx = mw.find("levelx") orelse return error.TestUnexpectedResult;
    try std.testing.expect(lx.link_objects);
    try std.testing.expectEqualStrings("threadx", lx.requires[0]);
    try std.testing.expectEqualStrings("port/levelx/src/lx_nor_driver_ra8_xspi.zig", lx.zig_sources[0].path);
    try std.testing.expectEqualStrings("port/levelx/inc", lx.app_include_dirs[0]);

    const nx = mw.find("netxduo") orelse return error.TestUnexpectedResult;
    try std.testing.expect(nx.link_objects);
    try std.testing.expectEqualStrings("threadx", nx.requires[0]);
    try std.testing.expectEqualStrings("port/netxduo/src/nx_ether_driver_ra8_eth.zig", nx.app_sources[0]);
    try std.testing.expectEqualStrings("port/netxduo/inc", nx.app_include_dirs[0]);
}
