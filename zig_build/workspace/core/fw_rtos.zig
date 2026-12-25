//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone build graph for `fw_rtos` (`RA8FW-1619` / `RA8FW-1620`).
//!
//! Steps:
//! - `zig build` Install static library for the requested target.
//! - `zig build test` Run deterministic host unit tests (scheduler, sync,
//! priority inheritance, MPUv8, grant isolation, TZ,
//! relocatable module loader).
//! - `zig build arm-check` Cross-compile the kernel + PendSV/SVC/SysTick inline
//! assembly for both Cortex-M85 and Cortex-M33
//! (`thumb-freestanding-eabihf`).

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;

    const rtos_mod = pb.addModule("fw_rtos", .{
        .root_source_file = pb.path("src/root.zig"),
    });

    const lib_mod = b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const lib = pb.addLibrary(.{
        .name = "fw_rtos",
        .linkage = .static,
        .root_module = lib_mod,
    });
    lib.bundle_compiler_rt = false;

    const module_pack_mod = b.createModule(.{
        .root_source_file = pb.path("src/module_pack.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    const host_rtos_mod = b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    module_pack_mod.addImport("fw_rtos", host_rtos_mod);
    const module_pack = b.addExecutable(.{
        .name = "module_pack",
        .root_module = module_pack_mod,
    });
    pb.exportArtifact("module_pack", module_pack);

    // Host unit tests (`zig build test`)
    const test_step = pb.addStep("test", "Run deterministic host RTOS and isolation unit tests");
    const perf_harness_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = pb.path("src/perf_harness.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(perf_harness_tests).step);

    const test_files = [_][]const u8{
        "tests/scheduler_test.zig",
        "tests/sync_test.zig",
        "tests/isolation_test.zig",
        "tests/module_fw_os_test.zig",
        "tests/pi_deadlock_stress_test.zig",
        "tests/mpu_fault_torture_test.zig",
        "tests/ipc_ring_soak_test.zig",
    };

    for (test_files) |path| {
        const test_mod = b.createModule(.{
            .root_source_file = pb.path(path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("fw_rtos", rtos_mod);
        const unit_tests = b.addTest(.{ .root_module = test_mod });
        const run_tests = b.addRunArtifact(unit_tests);
        test_step.dependOn(&run_tests.step);
    }

    _ = pb.addModule("rtos_runtime", .{
        .root_source_file = pb.path("src/runtime.zig"),
    });
    const tx_test_mod = b.createModule(.{
        .root_source_file = pb.path("src/runtime.zig"),
        .target = target,
        .optimize = optimize,
    });
    const tx_unit_tests = b.addTest(.{ .root_module = tx_test_mod });
    test_step.dependOn(&b.addRunArtifact(tx_unit_tests).step);

    // ARMv8-M cross-compile check (`zig build arm-check`)
    // Compiles PendSV/SVC/SysTick inline assembly for both Cortex-M85 and M33.
    const arm_check_step = pb.addStep(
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

    addArmCheckObject(pb, arm_check_step, "fw_rtos_m85", m85_target);
    addArmCheckObject(pb, arm_check_step, "fw_rtos_m33", m33_target);
    addTxCompatArmCheck(pb, arm_check_step, "rtos_runtime_m85", m85_target);
    addTxCompatArmCheck(pb, arm_check_step, "rtos_runtime_m33", m33_target);
}

fn addTxCompatArmCheck(
    pb: *ws.PkgBuilder,
    arm_check_step: *std.Build.Step,
    name: []const u8,
    arm_target: std.Build.ResolvedTarget,
) void {
    const b = pb.b;
    const obj_mod = b.createModule(.{
        .root_source_file = pb.path("src/runtime.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const obj = b.addObject(.{ .name = name, .root_module = obj_mod });
    const install_obj = b.addInstallFile(obj.getEmittedBin(), b.fmt("arm-check/{s}.o", .{name}));
    arm_check_step.dependOn(&install_obj.step);
}

fn addArmCheckObject(
    pb: *ws.PkgBuilder,
    arm_check_step: *std.Build.Step,
    name: []const u8,
    arm_target: std.Build.ResolvedTarget,
) void {
    const b = pb.b;
    const arm_rtos_mod = b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const entry_mod = b.createModule(.{
        .root_source_file = pb.path("tests/arm_check_entry.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    entry_mod.addImport("fw_rtos", arm_rtos_mod);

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
