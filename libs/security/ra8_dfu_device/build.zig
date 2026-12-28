//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for pure-Zig `ra8_dfu_device` (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const dfu_mod = b.dependency("ra8_dfu", .{ .target = target, .optimize = optimize }).module("ra8_dfu");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const usb_core_dep = b.dependency("ra8_usb_core", .{ .target = target, .optimize = optimize });
    const usb_rt_mod = usb_core_dep.module("ra8_usb_core_runtime");
    const ux_dcd_mod = usb_core_dep.module("ux_dcd_ra8_usb");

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
    usbx.addImport("ra8_usb_core_runtime", usb_rt_mod);
    device.addImport("usbx", usbx);

    const abi = b.createModule(.{
        .root_source_file = b.path("src/device.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi.addImport("device", device);
    abi.addImport("usbx", usbx);
    abi.addImport("ra8_dfu", dfu_mod);
    abi.addImport("ra8_hal", hal_mod);
    abi.addImport("ux_dcd_ra8_usb", ux_dcd_mod);

    const root_module = b.addModule("ra8_dfu_device", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_module.addImport("device_api", abi);
    root_module.addImport("device", device);

    const stubs_wf = b.addWriteFiles();
    const stubs_src = stubs_wf.add("dfu_device_hal_stubs.zig",
        \\// Temporary W5A->W5C host-test HAL stubs until `ra8_hal` dissolves `extern fn ra8_flash_*`.
        \\pub export fn ra8_flash_init(_: ?*const anyopaque) u16 { return 0; }
        \\pub export fn ra8_flash_open() u16 { return 0; }
        \\pub export fn ra8_flash_set_window(_: u32, _: u32) u16 { return 0; }
        \\pub export fn ra8_flash_write_block(_: u32, _: [*]const u8, _: u32) u16 { return 0; }
        \\
    );
    const abi_tests = b.addTest(.{ .root_module = abi });
    abi_tests.root_module.addObject(b.addObject(.{
        .name = "dfu_device_hal_stubs",
        .root_module = b.createModule(.{
            .root_source_file = stubs_src,
            .target = target,
            .optimize = optimize,
        }),
    }));

    const test_step = b.step("test", "Run Zig ra8_dfu_device tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = device })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = usbx })).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
}
