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

    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run_unit_tests = b.addRunArtifact(unit_tests);
    test_step.dependOn(&run_unit_tests.step);
}
