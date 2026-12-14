//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone build graph for `ra8_zig_rtos` (`RA8FW-1619` / `RA8FW-1620`).
//!
//! Steps:
//! - `zig build`           Install static library for the requested target.
//! - `zig build test`      Run deterministic host unit tests (scheduler, sync,
//!                         priority inheritance, MPUv8, grant isolation, TZ,
//!                         relocatable module loader).
//! - `zig build arm-check` Cross-compile the kernel + PendSV/SVC/SysTick inline
//!                         assembly for both Cortex-M85 and Cortex-M33
//!                         (`thumb-freestanding-eabihf`).

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const rtos_mod = b.addModule("ra8_zig_rtos", .{
        .root_source_file = b.path("src/root.zig"),
    });

    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const lib = b.addLibrary(.{
        .name = "ra8_zig_rtos",
        .linkage = .static,
        .root_module = lib_mod,
    });
    lib.bundle_compiler_rt = false;
    b.installArtifact(lib);

    const zmod_pack_mod = b.createModule(.{
        .root_source_file = b.path("src/zmod_pack.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    const host_rtos_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    zmod_pack_mod.addImport("ra8_zig_rtos", host_rtos_mod);
    const zmod_pack = b.addExecutable(.{
        .name = "zmod_pack",
        .root_module = zmod_pack_mod,
    });
    b.installArtifact(zmod_pack);

    // -----------------------------------------------------------------------
    // Host unit tests (`zig build test`)
    // -----------------------------------------------------------------------
    const test_step = b.step("test", "Run deterministic host RTOS and isolation unit tests");

    const test_files = [_][]const u8{
        "tests/scheduler_test.zig",
        "tests/sync_test.zig",
        "tests/isolation_test.zig",
        "tests/zmod_fw_os_test.zig",
    };

    for (test_files) |path| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("ra8_zig_rtos", rtos_mod);
        const unit_tests = b.addTest(.{ .root_module = test_mod });
        const run_tests = b.addRunArtifact(unit_tests);
        test_step.dependOn(&run_tests.step);
    }

    const tx_compat_mod = b.addModule("tx_compat", .{
        .root_source_file = b.path("src/tx_compat.zig"),
    });
    const tx_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/tx_compat_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    tx_test_mod.addImport("tx_compat", tx_compat_mod);
    const tx_unit_tests = b.addTest(.{ .root_module = tx_test_mod });
    test_step.dependOn(&b.addRunArtifact(tx_unit_tests).step);

    // -----------------------------------------------------------------------
    // ARMv8-M cross-compile check (`zig build arm-check`)
    // Compiles PendSV/SVC/SysTick inline assembly for both Cortex-M85 and M33.
    // -----------------------------------------------------------------------
    const arm_check_step = b.step(
        "arm-check",
        "Cross-compile ARMv8-M PendSV/SVC/SysTick inline asm for Cortex-M85 and Cortex-M33",
    );

    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });
    const m33_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m33 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });

    addArmCheckObject(b, arm_check_step, "ra8_zig_rtos_m85", m85_target);
    addArmCheckObject(b, arm_check_step, "ra8_zig_rtos_m33", m33_target);
    addTxCompatArmCheck(b, arm_check_step, "tx_compat_m85", m85_target);
    addTxCompatArmCheck(b, arm_check_step, "tx_compat_m33", m33_target);
}

fn addTxCompatArmCheck(
    b: *std.Build,
    arm_check_step: *std.Build.Step,
    name: []const u8,
    arm_target: std.Build.ResolvedTarget,
) void {
    const obj_mod = b.createModule(.{
        .root_source_file = b.path("src/tx_compat.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const obj = b.addObject(.{ .name = name, .root_module = obj_mod });
    const install_obj = b.addInstallFile(obj.getEmittedBin(), b.fmt("arm-check/{s}.o", .{name}));
    arm_check_step.dependOn(&install_obj.step);
}

fn addArmCheckObject(
    b: *std.Build,
    arm_check_step: *std.Build.Step,
    name: []const u8,
    arm_target: std.Build.ResolvedTarget,
) void {
    const arm_rtos_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const entry_mod = b.createModule(.{
        .root_source_file = b.path("tests/arm_check_entry.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    entry_mod.addImport("ra8_zig_rtos", arm_rtos_mod);

    const obj = b.addObject(.{
        .name = name,
        .root_module = entry_mod,
    });
    const install_obj = b.addInstallFile(
        obj.getEmittedBin(),
        b.fmt("arm-check/{s}.o", .{name}),
    );
    arm_check_step.dependOn(&install_obj.step);
}
