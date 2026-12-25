//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_rot_launch`: one unit, the default-deny rule, and
//! the exported entry points that sequence the gates in front of the copy-to-run
//! hand-off.
//!
//! The archive calls into both `ra8_rot` (trailer, signature, anti-rollback)
//! and `ra8_dfu` (the unauthenticated hand-off) through their C ABIs, so it
//! builds against neither: an app links all three.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const dfu_mod = b.dependency("ra8_dfu", .{ .target = target, .optimize = optimize }).module("ra8_dfu");
    const rot_mod = b.dependency("ra8_rot", .{ .target = target, .optimize = optimize }).module("ra8_rot");

    const logic = b.createModule(.{
        .root_source_file = b.path("src/internal/launch_gate.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi = b.createModule(.{
        .root_source_file = b.path("src/launch_gate.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi.addImport("launch_gate", logic);
    abi.addImport("ra8_dfu", dfu_mod);
    abi.addImport("ra8_rot", rot_mod);

    const root_module = b.addModule("ra8_rot_launch", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_module.addImport("launch_gate_api", abi);

    const library = b.addLibrary(.{
        .name = "ra8_rot_launch",
        .linkage = .static,
        .root_module = root_module,
    });
    // Bundle compiler_rt on hosted builds so standalone host test binaries
    // have Zig runtime helpers without shadowing newlib on Cortex-M.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);

    root_module.addImport("launch_gate", logic);
    const test_step = b.step("test", "Run Zig ra8_rot_launch tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = logic })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi })).step);
}
