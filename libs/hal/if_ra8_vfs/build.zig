//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the `fw_if_fs` adapter over one bound `ra8_io_vfs` mount.
//! The `test` step covers the path/timestamp/capability core and ABI membrane.
//!
//! No build options: every dependency below the adapter (the VFS, the
//! filesystem, and the portable facade) is a link-time seam on both the host
//! and the target, so nothing here is configured at compile time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const fw_if_api_mod = b.dependency("if", .{ .target = target, .optimize = optimize }).module("fw_if_api");
    const ra8_fs_mod = b.dependency("fw_fs", .{ .target = target, .optimize = optimize }).module("fw_fs");
    const ra8_io_mod = b.dependency("ra8_io", .{ .target = target, .optimize = optimize }).module("ra8_io");

    const library_module = b.addModule("if_ra8_vfs", .{
        .imports = &.{ .{ .name = "fw_if_api", .module = fw_if_api_mod }, .{ .name = "fw_fs", .module = ra8_fs_mod }, .{ .name = "ra8_io", .module = ra8_io_mod } },
        .root_source_file = b.path("src/fw_if_fs_ra8_vfs.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "if_ra8_vfs",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig if_ra8_vfs tests");
    const core_inline_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const core_inline_tests = b.addTest(.{ .root_module = core_inline_module });
    test_step.dependOn(&b.addRunArtifact(core_inline_tests).step);

    const vfs_inline_module = b.createModule(.{
        .imports = &.{ .{ .name = "fw_if_api", .module = fw_if_api_mod }, .{ .name = "fw_fs", .module = ra8_fs_mod }, .{ .name = "ra8_io", .module = ra8_io_mod } },
        .root_source_file = b.path("src/fw_if_fs_ra8_vfs.zig"),
        .target = target,
        .optimize = optimize,
    });
    const vfs_inline_tests = b.addTest(.{ .root_module = vfs_inline_module });
    test_step.dependOn(&b.addRunArtifact(vfs_inline_tests).step);
}
