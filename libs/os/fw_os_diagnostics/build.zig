//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_os_diagnostics`: standalone zero-dep pure-Zig library
//! for ordered non-destructive hardware bringup/manufacturing diagnostics,
//! JSON + E-Ink report formatters, soak/burn-in runner, and CRC-32 `'MFG1'`
//! manufacturing certificates. Target-agnostic module export with consumer guard
//! so external repos (e.g. `bsikar/ra8-dap-ereader`) import it cleanly via ZON.

const std = @import("std");

pub fn build(b: *std.Build) void {
    _ = b.addModule("fw_os_diagnostics", .{
        .root_source_file = b.path("src/root.zig"),
    });

    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const test_step = b.step("test", "Run Zig fw_os_diagnostics unit tests");
    const unit_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_mod })).step);

    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_obj = b.addObject(.{
        .name = "fw_os_diagnostics_m85",
        .root_module = m85_mod,
    });

    const m33_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabi,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m33 },
    });
    const m33_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m33_target,
        .optimize = .ReleaseSmall,
    });
    const m33_obj = b.addObject(.{
        .name = "fw_os_diagnostics_m33",
        .root_module = m33_mod,
    });

    const freestanding_step = b.step(
        "freestanding-check",
        "Verify freestanding Cortex-M85 and Cortex-M33 compilation",
    );
    freestanding_step.dependOn(&m85_obj.step);
    freestanding_step.dependOn(&m33_obj.step);
}
