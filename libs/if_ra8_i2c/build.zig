//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `if_ra8_i2c`, the RA8 RIIC adapter behind the neutral
//! `fw_if_i2c` interface.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const err = b.createModule(.{
        .root_source_file = b.path("src/err.zig"),
        .target = target,
        .optimize = optimize,
    });
    const adapter = b.addModule("if_ra8_i2c", .{
        .root_source_file = b.path("src/internal/i2c_adapter.zig"),
        .target = target,
        .optimize = optimize,
    });
    adapter.addImport("err", err);

    const test_step = b.step("test", "Run Zig if_ra8_i2c tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = adapter })).step);
}
