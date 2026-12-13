//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root build-graph bridge for `tools/ra8_gen` (RA8FW-1579): native Zig
//! generators replacing `scripts/gen/*` (SBOM, pinouts, driver status,
//! blue-noise mask, chapter map, ereader golden gate, and fixtures).

const std = @import("std");

pub const tool_step_description = "Build and install the native Zig generator tool (ra8_gen)";
pub const check_step_description = "Run native Zig generator checks (sbom, driver-status, bluenoise-mask, pinouts, chapter-map, atlas-verify)";

pub fn add(
    b: *std.Build,
    gen_tool_step: *std.Build.Step,
    gen_check_step: *std.Build.Step,
    zig_test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const lib_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_gen/src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = "ra8_gen",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/ra8_gen/src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const install = b.addInstallArtifact(exe, .{});
    gen_tool_step.dependOn(&install.step);

    const check_cmds: []const []const []const u8 = &.{
        &.{ "sbom", "--selftest" },
        &.{ "sbom", "--check" },
        &.{ "driver-status", "--selftest" },
        &.{ "driver-status", "--check" },
        &.{ "bluenoise-mask", "--check" },
        &.{ "pinouts", "--selftest" },
        &.{ "pinouts", "--check" },
        &.{ "chapter-map", "--check" },
        &.{"atlas-verify"},
    };
    for (check_cmds) |argv| {
        const run = b.addRunArtifact(exe);
        for (argv) |a| run.addArg(a);
        gen_check_step.dependOn(&run.step);
    }

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_gen/tests/core_gen_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("ra8_gen", lib_mod);
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
}
