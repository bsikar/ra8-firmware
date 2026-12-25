//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_net_pal`; the `test` step covers the frame ring
//! and the public PAL layer.
//!
//! No build options: the Ring-3 `ra8_eth` driver is a link-time seam on both
//! the host and the target, so nothing about this library is configured at
//! compile time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    _ = b.addModule("ra8_net_pal", .{
        .root_source_file = b.path("src/ra8_net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const library_module = b.createModule(.{
        .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "ra8_net_pal",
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
        .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = b.step("test", "Run Zig ra8_net_pal tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    const net_pal_facade_mod = b.createModule(.{
        .root_source_file = b.path("src/ra8_net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    const net_pal_facade_tests = b.addTest(.{ .root_module = net_pal_facade_mod });
    const net_pal_fixture_obj = b.addObject(.{
        .name = "ra8_net_pal_inline_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/abi_fixture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const net_pal_inline_mod = b.createModule(.{
        .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    net_pal_inline_mod.addObject(net_pal_fixture_obj);
    const net_pal_inline_tests = b.addTest(.{ .root_module = net_pal_inline_mod });
    test_step.dependOn(&b.addRunArtifact(net_pal_facade_tests).step);
    test_step.dependOn(&b.addRunArtifact(net_pal_inline_tests).step);
}
