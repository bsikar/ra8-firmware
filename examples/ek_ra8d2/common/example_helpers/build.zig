//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `examples/ek_ra8d2/common/example_helpers` (RA8FW-1916).
//! Exposes the shared pure-Zig `example_helpers` module for standalone
//! packages (such as `ra8_box_pair_zig`) as well as cross-built ARM examples.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const unwind: ?std.lang.UnwindTables = if (target.result.os.tag == .freestanding) .none else null;

    _ = b.addModule("example_helpers", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = unwind,
    });
}
