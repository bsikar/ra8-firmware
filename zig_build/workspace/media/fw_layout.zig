//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding build graph for `fw_layout`, the first-party Zig
//! EPUB XHTML/CSS cascade, box model, table, and inline layout engine
//! (RA8FW-1623) replacing `litehtml`.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;

    const fw_layout_mod = pb.addModule("fw_layout", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = pb.addLibrary(.{
        .name = "fw_layout",
        .linkage = .static,
        .root_module = fw_layout_mod,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const test_step = pb.addStep("test", "Run fw_layout unit and golden layout tests");

    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = pb.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const suite_mod = b.createModule(.{
        .root_source_file = pb.path("tests/layout_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    suite_mod.addImport("fw_layout", fw_layout_mod);
    const suite_tests = b.addTest(.{ .root_module = suite_mod });
    test_step.dependOn(&b.addRunArtifact(suite_tests).step);

    // Freestanding Cortex-M85 codegen verification (zero heap, zero libc/OS)
    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_pkg_mod = b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const arm_probe_mod = b.createModule(.{
        .root_source_file = pb.path("tests/freestanding_check.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_probe_mod.addImport("fw_layout", arm_pkg_mod);
    const arm_probe_exe = b.addExecutable(.{
        .name = "fw_layout_m85_probe.elf",
        .root_module = arm_probe_mod,
    });
    arm_probe_exe.entry = .{ .symbol_name = "_start" };
    const install_probe = b.addInstallFile(arm_probe_exe.getEmittedBin(), "freestanding/fw_layout_m85_probe.elf");
    const fs_step = pb.addStep("freestanding-check", "Compile full layout engine for thumb-freestanding-eabihf Cortex-M85");
    fs_step.dependOn(&install_probe.step);
}
