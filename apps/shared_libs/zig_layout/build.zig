//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding build graph for `zig_layout`, the first-party Zig
//! EPUB XHTML/CSS cascade, box model, table, and inline layout engine
//! (RA8FW-1623) replacing `litehtml`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const zig_layout_mod = b.addModule("zig_layout", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "zig_layout",
        .linkage = .static,
        .root_module = zig_layout_mod,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run zig_layout unit and golden layout tests");

    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const suite_mod = b.createModule(.{
        .root_source_file = b.path("tests/layout_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    suite_mod.addImport("zig_layout", zig_layout_mod);
    const suite_tests = b.addTest(.{ .root_module = suite_mod });
    test_step.dependOn(&b.addRunArtifact(suite_tests).step);
}
