//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `longstrip` (RA8FW-1156).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_core");
    const mem_mod = b.dependency("ra8_mem", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_mem");
    const jof_mod = b.dependency("jof", .{
        .target = target,
        .optimize = optimize,
    }).module("jof");

    const longstrip_mod = b.addModule("longstrip", .{
        .root_source_file = b.path("src/longstrip.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "ra8_core", .module = core_mod },
            .{ .name = "ra8_mem", .module = mem_mod },
            .{ .name = "jof", .module = jof_mod },
        },
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/longstrip_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .imports = &.{
            .{ .name = "longstrip", .module = longstrip_mod },
        },
    });
    const library = b.addLibrary(.{
        .name = "longstrip",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig longstrip tests");
    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/longstrip_abi_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "longstrip", .module = longstrip_mod },
        },
    });
    const ls_test = b.addTest(.{ .root_module = test_module });
    test_step.dependOn(&b.addRunArtifact(ls_test).step);
}
