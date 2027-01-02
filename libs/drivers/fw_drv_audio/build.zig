//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone build graph for `fw_drv_audio`: Zig audio IC drivers
//! (ES9039Q2M DAC, TLV320ADC5120 ADC, FSC-BT1058 Bluetooth UART AT,
//! XU316 USB audio bridge + USB2512B hub handoff, and safety-critical Omron
//! K404/K405 break-before-make relay & amplifier rail controller).

const std = @import("std");

pub fn build(b: *std.Build) void {
    const fw_if_mod = b.dependency("if", .{}).module("fw_if");

    // Export target-agnostic module so external consumers (e.g. bsikar/ra8-dap-ereader)
    // can import `fw_drv_audio` cleanly via build.zig.zon for host, M85, or M33.
    _ = b.addModule("fw_drv_audio", .{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });

    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });

    const library = b.addLibrary(.{
        .name = "fw_drv_audio",
        .linkage = .static,
        .root_module = lib_mod,
    });
    // A Cortex-M image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_drv_audio host unit tests");
    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });
    const unit_tests = b.addTest(.{ .root_module = test_mod });
    const run_tests = b.addRunArtifact(unit_tests);
    test_step.dependOn(&run_tests.step);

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
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });
    const m85_obj = b.addObject(.{
        .name = "fw_drv_audio_m85",
        .root_module = m85_mod,
    });
    const freestanding_step = b.step("freestanding-check", "Compile fw_drv_audio for Cortex-M85 freestanding");
    freestanding_step.dependOn(&m85_obj.step);
}
