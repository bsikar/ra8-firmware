//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_drv_power`: standalone pure-Zig power, thermal, and
//! USB-C PD IC drivers (`BQ25798`, `MAX17261`, `TPS25751S`, `TMP1075`,
//! `LTC2954`). Host-testable via mock bus traits and freestanding Cortex-M85
//! compatible with zero external dependencies or dynamic allocation.

const std = @import("std");

pub fn build(b: *std.Build) void {
    _ = b.addModule("fw_drv_power", .{
        .root_source_file = b.path("src/root.zig"),
    });

    // When imported as a ZON dependency by another package (e.g. ra8-dap-ereader),
    // expose only the target-agnostic module without installing artifacts or
    // declaring host-only build options.
    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "fw_drv_power",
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
    const unit_tests = b.addTest(.{ .root_module = test_module });
    const run_unit_tests = b.addRunArtifact(unit_tests);

    const test_step = b.step("test", "Run Zig fw_drv_power unit tests");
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
        .name = "fw_drv_power_m85",
        .root_module = m85_module,
    });
    const freestanding_step = b.step("freestanding-check", "Compile fw_drv_power for Cortex-M85 freestanding");
    freestanding_step.dependOn(&m85_obj.step);
}
