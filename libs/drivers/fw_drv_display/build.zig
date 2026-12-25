//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone pure-Zig build graph for `fw_drv_display`:
//! display, touch, frontlight, and camera flash IC drivers targeting
//! mock-bus host testing and freestanding Cortex-M85 (`thumb-freestanding-eabihf`).

const std = @import("std");

pub fn build(b: *std.Build) void {
    _ = b.addModule("fw_drv_display", .{
        .root_source_file = b.path("src/root.zig"),
    });

    // Consumer guard: when imported as a ZON dependency, expose only the
    // target-agnostic `fw_drv_display` module.
    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const lib_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = b.addLibrary(.{
        .name = "fw_drv_display",
        .linkage = .static,
        .root_module = lib_module,
    });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);

    // Freestanding Cortex-M85 compile check (zero heap / zero OS / zero libc).
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const freestanding_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const freestanding_lib = b.addLibrary(.{
        .name = "fw_drv_display_freestanding",
        .linkage = .static,
        .root_module = freestanding_mod,
    });
    freestanding_lib.link_function_sections = true;
    freestanding_lib.link_data_sections = true;
    freestanding_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "check-freestanding",
        "Compile fw_drv_display for thumb-freestanding-eabihf (cortex_m85)",
    );
    freestanding_step.dependOn(&freestanding_lib.step);

    const test_step = b.step("test", "Run fw_drv_display mock-bus unit tests");
    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const unit_tests = b.addTest(.{ .root_module = test_mod });
    const run_tests = b.addRunArtifact(unit_tests);
    test_step.dependOn(&run_tests.step);
}
