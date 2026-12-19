//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_shell`: pure freestanding-compatible Zig e-reader &
//! audio player UI shell static archive plus unit, PPM golden, and scripted
//! navigation flow test suites.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const shell_module = b.addModule("fw_shell", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "fw_shell",
        .linkage = .static,
        .root_module = shell_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run fw_shell unit, golden PPM, and navigation flow tests");

    const unit_tests = b.addTest(.{ .root_module = shell_module });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const golden_mod = b.createModule(.{
        .root_source_file = b.path("tests/golden_render_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_shell", .module = shell_module }},
    });
    const golden_tests = b.addTest(.{ .root_module = golden_mod });
    test_step.dependOn(&b.addRunArtifact(golden_tests).step);

    const flow_mod = b.createModule(.{
        .root_source_file = b.path("tests/navigation_flow_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_shell", .module = shell_module }},
    });
    const flow_tests = b.addTest(.{ .root_module = flow_mod });
    test_step.dependOn(&b.addRunArtifact(flow_tests).step);
}
