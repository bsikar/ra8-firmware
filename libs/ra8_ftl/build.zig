//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the Flash Translation Layer
//! core (`ra8_ftl`). CMake consumes the installed static library through the
//! unchanged `inc/ra8_ftl.h` C ABI; the `test` step covers the pure
//! allocation, bounds and capability core plus the ABI membrane driven over
//! a fake underlying block device.
//!
//! The mount lifecycle (`inc/ra8_ftl.h`'s ra8_ftl_mount / _sync / _unmount)
//! is part of the same archive: its decisions are `src/internal/mount.zig`
//! and its boundary rides the same ABI membrane.
//!
//! No build options: the underlying device is a caller-supplied
//! `ra8_io_blockdev_t`, so nothing here is configured at compile time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");
    const fw_if_mod = b.dependency("if", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_if");

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_core", .module = core_mod }},
        .root_source_file = b.path("src/ra8_ftl_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addImport("fw_if", fw_if_mod);

    const library = b.addLibrary(.{
        .name = "ra8_ftl",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_core", .module = core_mod }},
        .root_source_file = b.path("src/ra8_ftl_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addImport("fw_if", fw_if_mod);
    const mount_module = b.createModule(.{
        .root_source_file = b.path("src/internal/mount.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const mount_test_module = b.createModule(.{
        .root_source_file = b.path("tests/mount_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    mount_test_module.addImport("implementation", mount_module);
    const mount_tests = b.addTest(.{ .root_module = mount_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_mount_tests = b.addRunArtifact(mount_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = b.step("test", "Run Zig ra8_ftl tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_mount_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
