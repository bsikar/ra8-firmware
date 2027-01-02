//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig build graph for `fw_drv_ext`: zero-heap, freestanding
//! off-chip IC drivers (`MAX31865`, `NAU7802`, `GT911`, `PCF85063`, and
//! deterministic `ac_zero_cross` SSR/TRIAC modulator) over bus traits.

const std = @import("std");

pub fn build(b: *std.Build) void {
    _ = b.addModule("fw_drv_ext", .{
        .root_source_file = b.path("src/root.zig"),
    });

    // When imported as a ZON dependency by another package, expose only the
    // target-agnostic module without installing artifacts or host-only steps.
    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "fw_drv_ext",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const unit_tests = b.addTest(.{
        .name = "fw_drv_ext_tests",
        .root_module = test_module,
    });
    const run_unit_tests = b.addRunArtifact(unit_tests);

    const test_step = b.step("test", "Run host unit tests for fw_drv_ext");
    test_step.dependOn(&run_unit_tests.step);

    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_obj = b.addObject(.{
        .name = "fw_drv_ext_m85_check",
        .root_module = m85_module,
    });
    const freestanding_step = b.step(
        "freestanding-check",
        "Compile fw_drv_ext for Cortex-M85 thumb-freestanding-eabihf",
    );
    freestanding_step.dependOn(&m85_obj.step);
}
