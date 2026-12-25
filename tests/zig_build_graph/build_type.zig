//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The configurations build_type.zig declares, held against the REAL root
//! CMakeLists.txt (part of RA8FW-339).
//!
//! The listfile arrives as an anonymous import declared in build.zig, so it is
//! read at COMPILE time from the path the build graph itself names. A test
//! that opened it through std.fs would be asserting something about the
//! working directory it happened to run in, and would pass vacuously wherever
//! that guess was wrong.
//!
//! In its own file rather than in build_type.zig because build.zig imports
//! that module directly: an @embedFile of an import name only the test module
//! declares cannot compile in the build runner.

const std = @import("std");
const graph = @import("build_graph");
const arm_flags = graph.arm_flags;
const build_type = graph.build_type;
const mram_budget_check = graph.cross_image.mram_budget_check;

const build_zig_source = @embedFile("build_zig_source");

test {
    std.testing.refAllDecls(build_type);
}

test "build.zig defaults -Dbuild-type to Debug and guards -Dproduction-build" {
    try std.testing.expect(std.mem.indexOf(u8, build_zig_source, "orelse \"Debug\";") != null);
    try std.testing.expect(std.mem.indexOf(u8, build_zig_source, "\"production-build\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, build_zig_source, "\"production\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, build_zig_source, "validateProductionBuild") != null);

    try std.testing.expectEqual(build_type.BuildType.debug, build_type.default_build_type);
    try std.testing.expectEqual(build_type.BuildType.relwithdebinfo, build_type.shipping_build_type);
    try std.testing.expectEqual(std.lang.OptimizeMode.ReleaseSafe, build_type.release_tool_optimize);
    try std.testing.expect(!build_type.isShippingCapable(.debug));
    try std.testing.expect(build_type.isShippingCapable(.relwithdebinfo));
    try std.testing.expect(build_type.isShippingCapable(.release));
    try std.testing.expect(build_type.validateProductionBuild(true, .debug) != null);
    try std.testing.expect(build_type.validateProductionBuild(true, .relwithdebinfo) == null);
    try std.testing.expect(build_type.validateProductionBuild(true, .release) == null);
    try std.testing.expect(build_type.validateProductionBuild(false, .debug) == null);
}

fn containsFlag(flags: []const []const u8, needle: []const u8) bool {
    for (flags) |flag| {
        if (std.mem.eql(u8, flag, needle)) return true;
    }
    return false;
}

fn findCrossApp(name: []const u8) ?graph.cross_sources.CrossApp {
    for (graph.cross_apps) |app| {
        if (std.mem.eql(u8, app.name, name)) return app;
    }
    return null;
}

test "shipping targets pin at least RelWithDebInfo while local targets keep Debug" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const alloc = arena.allocator();

    const base = graph.cross_image.base();
    const debug_globals = build_type.globalsWithProduction(alloc, .debug, base, false);

    const dfu = findCrossApp("dfu_bootloader").?;
    const sb = findCrossApp("secure_boot_hil").?;
    const dev_app = findCrossApp("blink_hal").?;

    try std.testing.expectEqual(@as(?build_type.BuildType, .relwithdebinfo), dfu.min_build_type);
    try std.testing.expectEqual(@as(?build_type.BuildType, .relwithdebinfo), sb.min_build_type);
    try std.testing.expectEqual(@as(?build_type.BuildType, null), dev_app.min_build_type);

    const dfu_debug = build_type.globalsForTarget(alloc, debug_globals, dfu.min_build_type, base);
    try std.testing.expectEqual(build_type.BuildType.relwithdebinfo, dfu_debug.configuration.build_type);
    try std.testing.expectEqual(std.lang.OptimizeMode.ReleaseSmall, dfu_debug.configuration.zig_optimize);
    try std.testing.expect(containsFlag(dfu_debug.config_flags, "-Og"));
    try std.testing.expect(!containsFlag(dfu_debug.config_flags, "-DDEBUG"));

    const rel_globals = build_type.globalsWithProduction(alloc, .release, base, true);
    const dfu_release = build_type.globalsForTarget(alloc, rel_globals, dfu.min_build_type, base);
    try std.testing.expectEqual(build_type.BuildType.release, dfu_release.configuration.build_type);
    try std.testing.expect(dfu_release.production_build);
    try std.testing.expect(containsFlag(dfu_release.config_flags, "-Os"));

    const dev_debug = build_type.globalsForTarget(alloc, debug_globals, dev_app.min_build_type, base);
    try std.testing.expectEqual(build_type.BuildType.debug, dev_debug.configuration.build_type);
    try std.testing.expect(containsFlag(dev_debug.config_flags, "-O0"));

    try std.testing.expect(!containsFlag(arm_flags.globalDefines(false), arm_flags.production_define));
    try std.testing.expect(containsFlag(arm_flags.globalDefines(true), arm_flags.production_define));
}

test "MRAM budget parsing handles K and M suffixes" {
    try std.testing.expectEqual(@as(?u32, 128 * 1024), build_type.parseMramBytes("128K"));
    try std.testing.expectEqual(@as(?u32, 512 * 1024), build_type.parseMramBytes("512K"));
    try std.testing.expectEqual(@as(?u32, 1024 * 1024), build_type.parseMramBytes("1M"));
    try std.testing.expect(build_type.parseMramBytes("") == null);
    try std.testing.expect(build_type.parseMramBytes("128G") == null);

    var mram_capped: usize = 0;
    for (graph.cross_apps) |app| {
        const spec = app.mram_length orelse continue;
        mram_capped += 1;
        try std.testing.expect(build_type.parseMramBytes(spec) != null);
    }
    try std.testing.expect(mram_capped >= 4);

    try mram_budget_check.checkBudget("dfu_bootloader", 85_796, 128 * 1024);
    try std.testing.expectError(error.MramBudgetExceeded, mram_budget_check.checkBudget("dfu_bootloader", 128 * 1024 + 1, 128 * 1024));
    try std.testing.expectError(error.EmptyBinary, mram_budget_check.checkBudget("dfu_bootloader", 0, 128 * 1024));
}
