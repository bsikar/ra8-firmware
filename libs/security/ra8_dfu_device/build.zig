//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_dfu_device`: the pure DFU device state, the USBX
//! declarations, and the exported entry points that bind them to the `ra8_dfu`
//! programmer and the vendored USB stack.
//!
//! The archive reaches `ra8_dfu`, the HAL and USBX through their C ABIs, so
//! it builds against none of them: an app links all of them.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const dfu_mod = b.dependency("ra8_dfu", .{ .target = target, .optimize = optimize }).module("ra8_dfu");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const device = b.createModule(.{
        .root_source_file = b.path("src/internal/device.zig"),
        .target = target,
        .optimize = optimize,
    });
    const usbx = b.createModule(.{
        .root_source_file = b.path("src/internal/usbx.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi = b.createModule(.{
        .root_source_file = b.path("src/device.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi.addImport("device", device);
    abi.addImport("usbx", usbx);
    abi.addImport("ra8_dfu", dfu_mod);
    abi.addImport("ra8_hal", hal_mod);

    const root_module = b.addModule("ra8_dfu_device", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_module.addImport("device_api", abi);

    const library = b.addLibrary(.{
        .name = "ra8_dfu_device",
        .linkage = .static,
        .root_module = root_module,
    });
    // Bundle compiler_rt on hosted builds so standalone host test binaries
    // have Zig runtime helpers without shadowing newlib on Cortex-M.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);

    device.addImport("usbx", usbx);
    root_module.addImport("device", device);
    const test_step = b.step("test", "Run Zig ra8_dfu_device tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = device })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = usbx })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi })).step);
}
