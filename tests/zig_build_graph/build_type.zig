//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for build_type.zig configuration parsing, production guard, and MRAM budgets.

const std = @import("std");
const graph = @import("build_graph");
const build_type = graph.build_type;
const mram_budget_check = graph.cross_image.mram_budget_check;

test "build_type parses Debug, Release, and RelWithDebInfo case-insensitively" {
    try std.testing.expectEqual(@as(?build_type.BuildType, .debug), build_type.parse("Debug"));
    try std.testing.expectEqual(@as(?build_type.BuildType, .release), build_type.parse("release"));
    try std.testing.expectEqual(@as(?build_type.BuildType, .relwithdebinfo), build_type.parse("RelWithDebInfo"));
    try std.testing.expectEqual(@as(?build_type.BuildType, null), build_type.parse("MinSizeRel"));
}

test "production build refuses Debug and permits RelWithDebInfo/Release" {
    try std.testing.expect(build_type.validateProductionBuild(true, .debug) != null);
    try std.testing.expect(build_type.validateProductionBuild(true, .relwithdebinfo) == null);
    try std.testing.expect(build_type.validateProductionBuild(true, .release) == null);
    try std.testing.expect(build_type.validateProductionBuild(false, .debug) == null);
}

test "effectiveForTarget promotes Debug when min_build_type requires Release or RelWithDebInfo" {
    try std.testing.expectEqual(build_type.BuildType.relwithdebinfo, build_type.effectiveForTarget(.debug, .relwithdebinfo));
    try std.testing.expectEqual(build_type.BuildType.release, build_type.effectiveForTarget(.release, .relwithdebinfo));
    try std.testing.expectEqual(build_type.BuildType.debug, build_type.effectiveForTarget(.debug, null));
}

test "parseMramBytes handles K and M suffixes and every mram_length in cross_apps parses" {
    try std.testing.expectEqual(@as(?u64, 128 * 1024), build_type.parseMramBytes("128K"));
    try std.testing.expectEqual(@as(?u64, 512 * 1024), build_type.parseMramBytes("512K"));
    try std.testing.expectEqual(@as(?u64, 1024 * 1024), build_type.parseMramBytes("1M"));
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
