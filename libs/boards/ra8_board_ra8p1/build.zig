//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_board_ra8p1` (Zig RA8P1 board support package).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const zig_api_mod = b.addModule("ra8_board_ra8p1", .{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/zig_api.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "ra8_board_ra8p1",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_board_ra8p1 tests");

    inline for (.{
        "src/internal/vocab.zig",
        "src/internal/identity.zig",
        "src/internal/pins.zig",
        "src/internal/console.zig",
        "src/internal/workloads.zig",
        "src/internal/hooks.zig",
        "src/internal/rev1_peripherals.zig",
        "src/internal/bringup.zig",
    }) |src_path| {
        const inline_mod = b.createModule(.{
            .root_source_file = b.path(src_path),
            .target = target,
            .optimize = optimize,
        });
        const run_inline = b.addRunArtifact(b.addTest(.{ .root_module = inline_mod }));
        if (std.mem.eql(u8, src_path, "src/internal/workloads.zig")) {
            run_inline.setCwd(b.path("."));
        }
        test_step.dependOn(&run_inline.step);
    }
    const zig_api_tests = b.addTest(.{ .root_module = zig_api_mod });
    test_step.dependOn(&b.addRunArtifact(zig_api_tests).step);

    const impl_test_mod = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/ra8_board_ra8p1.zig"),
        .target = target,
        .optimize = optimize,
    });
    const impl_tests = b.addTest(.{ .root_module = impl_test_mod });
    test_step.dependOn(&b.addRunArtifact(impl_tests).step);

    const root_test_mod = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const root_tests = b.addTest(.{ .root_module = root_test_mod });
    test_step.dependOn(&b.addRunArtifact(root_tests).step);
}
