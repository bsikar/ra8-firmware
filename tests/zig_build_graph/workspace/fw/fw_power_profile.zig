//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_power_profile`: the power-profile accumulator core and
//! exported exported API.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;
    const core_mod = pb.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    _ = pb.addModule("fw_power_profile", .{
        .root_source_file = pb.path("src/internal/root.zig"),
    });

    const library = pb.addLibrary(.{
        .name = "fw_power_profile",
        .linkage = .static,
        .root_module = b.createModule(.{
            .imports = &.{.{ .name = "fw_core", .module = core_mod }},
            .root_source_file = pb.path("src/fw_power_profile.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    // The host C/C++ test executables are linked by the system toolchain, so
    // bundle Zig's runtime helpers into the archive they consume.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    // Rust ABI consumers use PIE executables through the system linker.
    library.root_module.pic = true;

    const implementation_module = b.createModule(.{
        .root_source_file = pb.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = pb.path("src/fw_power_profile.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = pb.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = pb.addStep("test", "Run Zig fw_power_profile tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
