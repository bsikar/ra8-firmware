//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_cache_store`.
//! the installed static archive through the exported ABI
//! C ABI; the `test` step covers the pure logic, the runtime exported API and
//! the mount / recovery path.
//!
//! The archive root is `src/root.zig` because the library is two files that
//! meet at the `priv_cache_store_*` symbols, and both have to be part of the
//! compilation for their exports to land. The tests deliberately do not share
//! that root: `tests/abi_test.zig` substitutes its own helpers over a RAM
//! medium, which only works while `mount.zig` is out of that binary. The
//! mount and primitive roots share the fake medium in `tests/cache_fake.zig`.
//!
//! No build options: the store has no compile-time switches.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    _ = b.addModule("fw_cache_store", .{
        .root_source_file = b.path("src/internal/root.zig"),
    });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "fw_cache_store",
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
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/fw_cache_store.zig"),
        .target = target,
        .optimize = optimize,
    });
    const mount_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/mount.zig"),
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
    mount_test_module.addImport("mount", mount_module);
    const mount_tests = b.addTest(.{ .root_module = mount_test_module });

    const primitives_test_module = b.createModule(.{
        .root_source_file = b.path("tests/primitives_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    primitives_test_module.addImport("mount", mount_module);
    const primitives_tests = b.addTest(.{ .root_module = primitives_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_mount_tests = b.addRunArtifact(mount_tests);
    const run_primitives_tests = b.addRunArtifact(primitives_tests);
    const test_step = b.step("test", "Run Zig fw_cache_store tests");
    const core_inline_tests = b.addTest(.{ .root_module = implementation_module });
    test_step.dependOn(&b.addRunArtifact(core_inline_tests).step);
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_mount_tests.step);
    test_step.dependOn(&run_primitives_tests.step);
}
