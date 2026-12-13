//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 USB 2.0 Device & Host stack (`ra8_zig_usb`).
//! Zero heap allocation; hardware-agnostic DCD/HCD traits with `ra8_hal` adapter.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const usb_mod = b.addModule("ra8_zig_usb", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib = b.addLibrary(.{
        .name = "ra8_zig_usb",
        .linkage = .static,
        .root_module = usb_mod,
    });
    lib.bundle_compiler_rt = target.result.os.tag != .freestanding;
    b.installArtifact(lib);

    // Freestanding Cortex-M85 compile check to prove zero OS/heap dependencies.
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_lib = b.addLibrary(.{
        .name = "ra8_zig_usb_cm85",
        .linkage = .static,
        .root_module = cm85_mod,
    });
    cm85_lib.bundle_compiler_rt = false;
    const check_freestanding = b.step("check-freestanding", "Verify thumb-freestanding Cortex-M85 build");
    check_freestanding.dependOn(&cm85_lib.step);

    const test_step = b.step("test", "Run all ra8_zig_usb unit and wire-loopback tests");

    const test_files = [_][]const u8{
        "tests/ch9_desc_test.zig",
        "tests/device_cdc_test.zig",
        "tests/device_msc_test.zig",
        "tests/device_hid_test.zig",
        "tests/device_dfu_test.zig",
        "tests/device_uac_test.zig",
        "tests/host_hub_test.zig",
        "tests/host_cdc_ecm_test.zig",
        "tests/ra8_hal_adapter_test.zig",
        "tests/composite_and_edge_test.zig",
    };

    for (test_files) |tf| {
        const mod = b.createModule(.{
            .root_source_file = b.path(tf),
            .target = target,
            .optimize = optimize,
        });
        mod.addImport("ra8_zig_usb", usb_mod);
        const t = b.addTest(.{ .root_module = mod });
        const run_t = b.addRunArtifact(t);
        test_step.dependOn(&run_t.step);
    }
}
