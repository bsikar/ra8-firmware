//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_usb_pal`; the `test` step covers the per-endpoint
//! ring, descriptor/compose/open internals, and the C ABI membranes.
//!
//! No build options: the Ring-3 `ra8_usb` driver and the logger are link-time
//! seams on both the host and the target, so nothing here is configured at
//! compile time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    _ = b.addModule("ra8_usb_pal", .{
        .root_source_file = b.path("src/ra8_usb_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const pal_imports = &[_]std.Build.Module.Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "ra8_hal", .module = hal_mod },
    };

    const library_module = b.createModule(.{
        .imports = pal_imports,
        .root_source_file = b.path("src/ra8_usb_pal_abi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "ra8_usb_pal",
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
    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_module = b.createModule(.{
        .imports = pal_imports,
        .root_source_file = b.path("src/ra8_usb_pal_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const desc_abi_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_usb_desc_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const desc_abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/desc_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    desc_abi_test_module.addImport("desc_abi", desc_abi_module);
    const desc_abi_tests = b.addTest(.{ .root_module = desc_abi_test_module });

    const compose_abi_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_usb_compose_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const compose_abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/compose_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    compose_abi_test_module.addImport("compose_abi", compose_abi_module);
    const compose_abi_tests = b.addTest(.{ .root_module = compose_abi_test_module });

    const device_open_abi_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_usb_device_open_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const device_open_abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/device_open_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    device_open_abi_test_module.addImport("open_abi", device_open_abi_module);
    const device_open_abi_tests = b.addTest(.{ .root_module = device_open_abi_test_module });

    const test_step = b.step("test", "Run Zig ra8_usb_pal tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
    test_step.dependOn(&b.addRunArtifact(desc_abi_tests).step);
    test_step.dependOn(&b.addRunArtifact(compose_abi_tests).step);
    test_step.dependOn(&b.addRunArtifact(device_open_abi_tests).step);
}
