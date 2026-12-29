//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `fw_fs`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    // No unwind tables in a freestanding archive, as in ra8_hal's (RA8FW-571).
    const unwind: ?std.lang.UnwindTables = if (target.result.os.tag == .freestanding) .none else null;

    _ = b.addModule("fw_fs", .{
        .root_source_file = b.path("src/fw_fs.zig"),
    });

    const root = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    const library = b.addLibrary(.{ .name = "fw_fs", .linkage = .static, .root_module = root });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.bundle_compiler_rt = false;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_fs tests");
    const inline_tests = b.addTest(.{ .root_module = root });
    test_step.dependOn(&b.addRunArtifact(inline_tests).step);
}
