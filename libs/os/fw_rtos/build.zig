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

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const rtos_opts = b.addOptions();
    rtos_opts.addOption(bool, "has_fw_core", false);
    const rtos_opts_mod = rtos_opts.createModule();
    const rtos_mod = b.addModule("fw_rtos", .{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "rtos_options", .module = rtos_opts_mod }},
    });

    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "rtos_options", .module = rtos_opts_mod }},
        .target = target,
        .optimize = optimize,
    });
    const lib = b.addLibrary(.{
        .name = "fw_rtos",
        .linkage = .static,
        .root_module = lib_mod,
    });
    lib.bundle_compiler_rt = false;
    b.installArtifact(lib);

    const module_pack_mod = b.createModule(.{
        .root_source_file = b.path("src/module_pack.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    const host_rtos_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "rtos_options", .module = rtos_opts_mod }},
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    module_pack_mod.addImport("fw_rtos", host_rtos_mod);
    const module_pack = b.addExecutable(.{
        .name = "module_pack",
        .root_module = module_pack_mod,
    });
    b.installArtifact(module_pack);

    // Host unit tests (`zig build test`)
    const test_step = b.step("test", "Run deterministic host RTOS and isolation unit tests");
    const perf_harness_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/perf_harness.zig"),
            .imports = &.{.{ .name = "rtos_options", .module = rtos_opts_mod }},
            .target = target,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(perf_harness_tests).step);
    const hooks_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/hooks.zig"),
            .imports = &.{.{ .name = "rtos_options", .module = rtos_opts_mod }},
            .target = target,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(hooks_tests).step);

    const test_files = [_][]const u8{
        "src/scheduler.zig",
        "src/sync.zig",
        "src/mpu.zig",
        "src/fw_os_rtos.zig",
        "src/fault_contain.zig",
        "src/ipc_ring.zig",
        "src/module_loader.zig",
        "src/arch_armv8m.zig",
        "src/cpu1_boot.zig",
    };

    for (test_files) |path| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("rtos_options", rtos_opts_mod);
        const unit_tests = b.addTest(.{ .root_module = test_mod });
        const run_tests = b.addRunArtifact(unit_tests);
        test_step.dependOn(&run_tests.step);
    }

    _ = b.addModule("rtos_runtime", .{
        .root_source_file = b.path("src/runtime.zig"),
        .imports = &.{
            .{ .name = "rtos_options", .module = rtos_opts_mod },
            .{ .name = "fw_rtos", .module = rtos_mod },
        },
    });
    const runtime_test_mod = b.createModule(.{
        .root_source_file = b.path("src/runtime.zig"),
        .imports = &.{
            .{ .name = "rtos_options", .module = rtos_opts_mod },
            .{ .name = "fw_rtos", .module = rtos_mod },
        },
        .target = target,
        .optimize = optimize,
    });
    const runtime_unit_tests = b.addTest(.{ .root_module = runtime_test_mod });
    test_step.dependOn(&b.addRunArtifact(runtime_unit_tests).step);

    // ARMv8-M cross-compile check (`zig build arm-check`)
    // Compiles PendSV/SVC/SysTick inline assembly for both Cortex-M85 and M33.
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

    addArmCheckObject(b, arm_check_step, "fw_rtos_m85", m85_target, rtos_opts_mod);
    addArmCheckObject(b, arm_check_step, "fw_rtos_m33", m33_target, rtos_opts_mod);
    addRuntimeArmCheck(b, arm_check_step, "rtos_runtime_m85", m85_target, rtos_opts_mod);
    addRuntimeArmCheck(b, arm_check_step, "rtos_runtime_m33", m33_target, rtos_opts_mod);
}

fn addRuntimeArmCheck(
    b: *std.Build,
    arm_check_step: *std.Build.Step,
    name: []const u8,
    arm_target: std.Build.ResolvedTarget,
    rtos_opts_mod: *std.Build.Module,
) void {
    const arm_rtos_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "rtos_options", .module = rtos_opts_mod }},
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const obj_mod = b.createModule(.{
        .root_source_file = b.path("src/runtime.zig"),
        .imports = &.{
            .{ .name = "rtos_options", .module = rtos_opts_mod },
            .{ .name = "fw_rtos", .module = arm_rtos_mod },
        },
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
    rtos_opts_mod: *std.Build.Module,
) void {
    const arm_rtos_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "rtos_options", .module = rtos_opts_mod }},
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const entry_mod = b.createModule(.{
        .root_source_file = b.path("tests/arm_check_entry.zig"),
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
