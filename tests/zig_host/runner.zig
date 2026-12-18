// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Legacy C unit-test runner stub (zero first-party C test suites remain).

const std = @import("std");
const core_hal = @import("core_hal.zig");
const test_catalog = @import("test_catalog.zig");

pub const RunnerOptions = struct {
    target: std.Build.ResolvedTarget,
    c_optimize: std.lang.Optimize,
    zig_optimize: std.lang.Optimize = .safe,
    consolidate: bool,
    repo_root: []const u8,
};

pub fn wireStandardTests(
    _: *std.Build,
    _: core_hal.CoreHalBundle,
    _: []const test_catalog.TestEntry,
    _: RunnerOptions,
    _: *std.Build.Step,
    _: *std.Build.Step,
) usize {
    return 0;
}
