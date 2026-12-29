//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding-capable Zig 0.17.0 package implementing a first-party
//! TrueType/OpenType outline parser and scanline glyph rasterizer (`fw_ttf`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const ttf_mod = b.addModule("fw_ttf", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const lib = b.addLibrary(.{
        .name = "fw_ttf",
        .linkage = .static,
        .root_module = lib_mod,
    });
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    b.installArtifact(lib);

    // Freestanding Cortex-M85 compilation check (zero OS/libc/heap dependencies).
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const arm_lib = b.addLibrary(.{
        .name = "fw_ttf_m85",
        .linkage = .static,
        .root_module = arm_mod,
    });
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step("freestanding-check", "Verify Cortex-M85 thumb-freestanding-eabihf compilation");
    freestanding_step.dependOn(&arm_lib.step);

    const test_step = b.step("test", "Run fw_ttf unit, golden, and fuzz tests");

    const ttf_under_test = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    ttf_under_test.addAnonymousImport("ahem_ttf", .{
        .root_source_file = b.path("../../../tests/fixtures/ahem.ttf"),
    });
    ttf_under_test.addAnonymousImport("literata_latin1_ttf", .{
        .root_source_file = b.path("../../os/fw_fonts/literata_latin1.ttf"),
    });
    ttf_under_test.addAnonymousImport("literata_regular_ttf", .{
        .root_source_file = b.path("../../os/fw_fonts/Literata-Regular.ttf"),
    });
    ttf_under_test.addAnonymousImport("ui_sans_ttf", .{
        .root_source_file = b.path("../../os/fw_fonts/RA8UISans/RA8UISans-Regular.ttf"),
    });
    const inline_tests = b.addTest(.{ .root_module = ttf_under_test });
    const run_inline_tests = b.addRunArtifact(inline_tests);
    ra8_build.configureHostTestRun(b, test_step, inline_tests, run_inline_tests);
    test_step.dependOn(&run_inline_tests.step);
    _ = ttf_mod;
}
