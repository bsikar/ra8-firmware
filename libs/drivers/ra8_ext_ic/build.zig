//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Off-chip board IC drivers and external device register maps (`ra8_ext_ic`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const off_target = b.option(bool, "off_target", "Enable host-mode test shims") orelse
        (target.result.os.tag != .freestanding);
    const has_fw_ov5640 = b.option(bool, "has_fw_ov5640", "Link live fw_ov5640 driver") orelse true;

    const opts = b.addOptions();
    opts.addOption(bool, "off_target", off_target);
    opts.addOption(bool, "has_fw_ov5640", has_fw_ov5640);
    opts.addOption(bool, "has_core_arch", true);
    const opts_mod = opts.createModule();

    const fw_core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fw_if_mod = b.dependency("if", .{ .target = target, .optimize = optimize }).module("fw_if");
    const ra8_hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const camera_abi_types_mod = b.dependency("fw_camera", .{ .target = target, .optimize = optimize }).module("camera_abi_types");
    const fw_ov5640_mod = b.dependency("fw_ov5640", .{ .target = target, .optimize = optimize }).module("fw_ov5640");

    const ext_regs_mod = b.addModule("ra8_ext_regs", .{
        .root_source_file = b.path("src/regs/root.zig"),
    });

    const ext_ic_mod = b.addModule("ra8_ext_ic", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "ra8_ext_ic_options", .module = opts_mod },
            .{ .name = "fw_core", .module = fw_core_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
            .{ .name = "ra8_hal", .module = ra8_hal_mod },
            .{ .name = "camera_abi_types", .module = camera_abi_types_mod },
            .{ .name = "fw_ov5640", .module = fw_ov5640_mod },
        },
    });

    const test_step = b.step("test", "Run ra8_ext_ic unit tests");

    const unit_sources = [_][]const u8{
        "src/internal/fuelgauge.zig",
        "src/internal/touch.zig",
        "src/internal/epaper_devinfo.zig",
        "src/internal/epaper_geom.zig",
        "src/internal/epaper.zig",
        "src/internal/ble.zig",
        "src/internal/sdcard.zig",
        "src/internal/ether_phy.zig",
        "src/internal/rmac_phy_drv.zig",
        "src/camera_ov5640_open.zig",
        "src/root.zig",
    };

    for (unit_sources) |src| {
        const mod = b.createModule(.{
            .root_source_file = b.path(src),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "ra8_ext_ic_options", .module = opts_mod },
                .{ .name = "fw_core", .module = fw_core_mod },
                .{ .name = "fw_if", .module = fw_if_mod },
                .{ .name = "ra8_hal", .module = ra8_hal_mod },
                .{ .name = "camera_abi_types", .module = camera_abi_types_mod },
                .{ .name = "fw_ov5640", .module = fw_ov5640_mod },
            },
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    const regs_test_mod = b.createModule(.{
        .root_source_file = b.path("src/regs/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = regs_test_mod })).step);
    _ = ext_ic_mod;

    // Freestanding Cortex-M85 verification for ra8_ext_ic.
    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .os_tag = .freestanding,
        .abi = .eabihf,
    });
    const arm_fw_if = b.dependency("if", .{ .target = arm_target, .optimize = .ReleaseSmall }).module("fw_if");
    const check_mod = b.createModule(.{
        .root_source_file = b.path("tests/freestanding_check.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    check_mod.addImport("ra8_ext_regs", ext_regs_mod);
    const arm_units = [_]struct { name: []const u8, src: []const u8 }{
        .{ .name = "internal_fuelgauge", .src = "src/internal/fuelgauge.zig" },
        .{ .name = "internal_touch", .src = "src/internal/touch.zig" },
        .{ .name = "internal_epaper", .src = "src/internal/epaper.zig" },
        .{ .name = "internal_ble", .src = "src/internal/ble.zig" },
        .{ .name = "internal_sdcard", .src = "src/internal/sdcard.zig" },
        .{ .name = "internal_ether_phy", .src = "src/internal/ether_phy.zig" },
        .{ .name = "internal_rmac_phy_drv", .src = "src/internal/rmac_phy_drv.zig" },
    };
    for (arm_units) |u| {
        const um = b.createModule(.{
            .root_source_file = b.path(u.src),
            .target = arm_target,
            .optimize = .ReleaseSmall,
        });
        um.addImport("fw_if", arm_fw_if);
        check_mod.addImport(u.name, um);
    }
    const check_lib = b.addLibrary(.{
        .name = "ra8_ext_ic_freestanding_check",
        .linkage = .static,
        .root_module = check_mod,
    });
    check_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "freestanding-check",
        "Verify thumb-freestanding-eabihf Cortex-M85 compilation of ra8_ext_ic",
    );
    freestanding_step.dependOn(&check_lib.step);
}
