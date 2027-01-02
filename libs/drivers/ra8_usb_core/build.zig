//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 USB 2.0 Device & Host stack (`ra8_usb_core`).
//! Exports stack and native Zig USB device runtime (`ra8_usb_core_runtime`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn addFreestandingChecks(b: *std.Build) void {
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
    const cm85_rtos_opts = b.addOptions();
    cm85_rtos_opts.addOption(bool, "has_rtos_runtime", false);
    const cm85_usb_types_mod = b.createModule(.{
        .root_source_file = b.path("src/usb_types.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_usb_types_mod.addOptions("usb_rtos_options", cm85_rtos_opts);
    const cm85_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/usb_runtime.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_compat_mod.addImport("ra8_usb_core", cm85_mod);
    cm85_compat_mod.addImport("usb_types", cm85_usb_types_mod);
    const cm85_usb_pal = b.dependency("ra8_usb_pal", .{ .target = cm85_target, .optimize = .ReleaseSmall }).module("ra8_usb_pal");
    const cm85_fw_core = cm85_usb_pal.import_table.get("fw_core").?;
    const cm85_ra8_hal = cm85_usb_pal.import_table.get("ra8_hal").?;
    const cm85_ra8_regs = cm85_ra8_hal.import_table.get("ra8_regs").?;
    const cm85_dcd_mod = b.createModule(.{
        .root_source_file = b.path("src/ra8_usb_dcd.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_dcd_mod.addImport("fw_core", cm85_fw_core);
    cm85_dcd_mod.addImport("ra8_hal", cm85_ra8_hal);
    cm85_dcd_mod.addImport("ra8_regs", cm85_ra8_regs);
    cm85_dcd_mod.addImport("ra8_usb_pal", cm85_usb_pal);
    cm85_dcd_mod.addImport("usb_types", cm85_usb_types_mod);
    const cm85_dcd_opts = b.addOptions();
    cm85_dcd_opts.addOption(bool, "polled_only", false);
    cm85_dcd_opts.addOption(bool, "ns_alias", false);
    cm85_dcd_opts.addOption(bool, "log_info", false);
    cm85_dcd_opts.addOption(bool, "enable_diag", false);
    cm85_dcd_mod.addImport("ra8_usb_core_runtime", cm85_compat_mod);
    cm85_dcd_mod.addImport("usb_dcd_options", cm85_dcd_opts.createModule());
    const cm85_inq_mod = b.createModule(.{
        .root_source_file = b.path("src/msc_inquiry.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_inq_mod.addImport("usb_types", cm85_usb_types_mod);

    const check_freestanding = b.step("check-freestanding", "Verify thumb-freestanding Cortex-M85 build");
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_core_cm85", .root_module = cm85_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_core_runtime_cm85", .root_module = cm85_compat_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_dcd_cm85", .root_module = cm85_dcd_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_inq_cm85", .root_module = cm85_inq_mod }).step);
}

fn addTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    is_freestanding: bool,
    usb_mod: *std.Build.Module,
    compat_mod: *std.Build.Module,
    usb_types_mod: *std.Build.Module,
    fw_core_mod: *std.Build.Module,
    ra8_hal_mod: *std.Build.Module,
    ra8_regs_mod: *std.Build.Module,
    ra8_usb_pal_mod: *std.Build.Module,
    dcd_opts_mod: *std.Build.Module,
) void {
    const test_step = b.step("test", "Run all ra8_usb_core unit, compat, and wire-loopback tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = usb_mod })).step);

    _ = compat_mod;
    _ = usb_types_mod;
    const test_rtos_opts = b.addOptions();
    test_rtos_opts.addOption(bool, "has_rtos_runtime", false);
    const test_usb_types_mod = b.createModule(.{
        .root_source_file = b.path("src/usb_types_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_usb_types_mod.addOptions("usb_rtos_options", test_rtos_opts);
    const test_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/usb_runtime.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "ra8_usb_core", .module = usb_mod },
            .{ .name = "usb_types", .module = test_usb_types_mod },
        },
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_compat_mod })).step);

    if (!is_freestanding) {
        const test_fw_core_mod = b.createModule(.{
            .root_source_file = b.path("tests/test_fw_core.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "real_fw_core", .module = fw_core_mod }},
        });
        const test_ra8_hal_mod = b.createModule(.{
            .root_source_file = b.path("tests/test_ra8_hal.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "real_ra8_hal", .module = ra8_hal_mod }},
        });

        const dcd_mod = b.createModule(.{
            .root_source_file = b.path("src/ra8_usb_dcd.zig"),
            .target = target,
            .optimize = optimize,
        });
        dcd_mod.addImport("fw_core", test_fw_core_mod);
        dcd_mod.addImport("ra8_hal", test_ra8_hal_mod);
        dcd_mod.addImport("ra8_regs", ra8_regs_mod);
        dcd_mod.addImport("ra8_usb_pal", ra8_usb_pal_mod);
        dcd_mod.addImport("usb_types", test_usb_types_mod);
        dcd_mod.addImport("usb_dcd_options", dcd_opts_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = dcd_mod })).step);

        const inq_mod = b.createModule(.{
            .root_source_file = b.path("src/msc_inquiry.zig"),
            .target = target,
            .optimize = optimize,
        });
        inq_mod.addImport("usb_types", test_usb_types_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = inq_mod })).step);
    }
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const usb_rtos_opts = b.addOptions();
    usb_rtos_opts.addOption(bool, "has_rtos_runtime", false);
    const usb_types_mod = b.addModule("usb_types", .{
        .root_source_file = b.path("src/usb_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    usb_types_mod.addOptions("usb_rtos_options", usb_rtos_opts);

    const usb_mod = b.addModule("ra8_usb_core", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const compat_mod = b.addModule("ra8_usb_core_runtime", .{
        .root_source_file = b.path("src/usb_runtime.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "ra8_usb_core", .module = usb_mod },
            .{ .name = "usb_types", .module = usb_types_mod },
        },
    });

    const fw_core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const ra8_hal_dep = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize });
    const ra8_hal_mod = ra8_hal_dep.module("ra8_hal");
    const ra8_regs_mod = ra8_hal_dep.module("ra8_regs");
    const ra8_usb_pal_mod = b.dependency("ra8_usb_pal", .{ .target = target, .optimize = optimize }).module("ra8_usb_pal");

    const enable_diag_opt = b.option(
        bool,
        "enable-diag",
        "Enable USB DCD diagnostic history and trace rings",
    ) orelse !is_freestanding;
    const dcd_opts = b.addOptions();
    dcd_opts.addOption(bool, "polled_only", false);
    dcd_opts.addOption(bool, "ns_alias", false);
    dcd_opts.addOption(bool, "log_info", false);
    dcd_opts.addOption(bool, "enable_diag", enable_diag_opt);
    const dcd_opts_mod = dcd_opts.createModule();

    _ = b.addModule("ra8_usb_dcd", .{
        .root_source_file = b.path("src/ra8_usb_dcd.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = fw_core_mod },
            .{ .name = "ra8_hal", .module = ra8_hal_mod },
            .{ .name = "ra8_regs", .module = ra8_regs_mod },
            .{ .name = "ra8_usb_pal", .module = ra8_usb_pal_mod },
            .{ .name = "usb_types", .module = usb_types_mod },
            .{ .name = "ra8_usb_core_runtime", .module = compat_mod },
            .{ .name = "usb_dcd_options", .module = dcd_opts_mod },
        },
    });

    addFreestandingChecks(b);
    addTests(b, target, optimize, is_freestanding, usb_mod, compat_mod, usb_types_mod, fw_core_mod, ra8_hal_mod, ra8_regs_mod, ra8_usb_pal_mod, dcd_opts_mod);
}
