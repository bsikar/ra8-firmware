//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_board_fpb_ra4t1` (FPB-RA4T1 Cortex-M33 board support package).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const board_imports = &[_]std.Build.Module.Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "ra8_hal", .module = hal_mod },
    };

    const board_mod = b.addModule("ra8_board_fpb_ra4t1", .{
        .imports = board_imports,
        .root_source_file = b.path("src/ra8_board_fpb_ra4t1.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "ra8_board_fpb_ra4t1",
        .linkage = .static,
        .root_module = b.createModule(.{
            .imports = board_imports,
            .root_source_file = b.path("src/ra8_board_fpb_ra4t1.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
        }),
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_board_fpb_ra4t1 host unit tests");

    inline for (.{
        "src/boot/startup.zig",
        "src/internal/vocab.zig",
        "src/internal/hooks.zig",
        "src/internal/pins.zig",
        "src/internal/clocks.zig",
        "src/internal/bringup.zig",
    }) |src_path| {
        const mod = b.createModule(.{
            .imports = board_imports,
            .root_source_file = b.path(src_path),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    const root_tests = b.addTest(.{ .root_module = board_mod });
    test_step.dependOn(&b.addRunArtifact(root_tests).step);
}
