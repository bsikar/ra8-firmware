//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_sync`: pure freestanding-compatible Zig library for
//! OPDS 1.2 catalog browsing, Calibre/Kavita/Komga clients, resumable chunked
//! HTTP downloads with SHA-256 verification, embedded LAN Web-UI book-drop
//! server, and KOSync reading-progress/bookmark sync over pluggable traits.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const sync_mod = b.addModule("fw_sync", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "fw_sync",
        .linkage = .static,
        .root_module = sync_mod,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_sync unit and integration tests");

    const unit_test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const unit_tests = b.addTest(.{ .root_module = unit_test_mod });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const integration_mod = b.createModule(.{
        .root_source_file = b.path("tests/integration_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    integration_mod.addImport("fw_sync", sync_mod);
    const integration_tests = b.addTest(.{ .root_module = integration_mod });
    test_step.dependOn(&b.addRunArtifact(integration_tests).step);

    // Freestanding Cortex-M85 compile gate: forces semantic analysis & codegen
    // of every major subsystem under thumb-freestanding-eabihf with zero heap.
    const freestanding_step = b.step(
        "freestanding-check",
        "Verify freestanding thumb-freestanding-eabihf Cortex-M85 codegen",
    );
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_sync_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_smoke_mod = b.createModule(.{
        .root_source_file = b.path("tests/freestanding_smoke.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    m85_smoke_mod.addImport("fw_sync", m85_sync_mod);
    const m85_smoke_obj = b.addObject(.{
        .name = "fw_sync_m85_smoke",
        .root_module = m85_smoke_mod,
    });
    freestanding_step.dependOn(&m85_smoke_obj.step);

    const m85_lib_obj = b.addObject(.{
        .name = "fw_sync_m85_lib",
        .root_module = m85_sync_mod,
    });
    freestanding_step.dependOn(&m85_lib_obj.step);
}
