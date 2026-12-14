//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `if_ra8_gpio`, the RA8 IOPORT adapter behind the neutral
//! `fw_if_gpio` interface.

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
    const adapter = b.addModule("if_ra8_gpio", .{
        .root_source_file = b.path("src/internal/gpio_adapter.zig"),
        .target = target,
        .optimize = optimize,
    });
    adapter.addImport("err", err);

    const test_step = b.step("test", "Run Zig if_ra8_gpio tests");
    const adapter_test = b.createModule(.{
        .root_source_file = b.path("tests/gpio_adapter_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    adapter_test.addImport("err", err);
    adapter_test.addImport("gpio_adapter", adapter);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = adapter_test })).step);
}
