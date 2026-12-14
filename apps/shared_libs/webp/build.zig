//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig WebP facade (`apps/shared_libs/webp`, RA8FW-1591):
//! implements `inc/ra8_webp.h` and the `ra8_imgdec` adapter directly on top of
//! the first-party freestanding `apps/shared_libs/zig_webp` decoder with zero
//! dynamic heap allocation.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const webp_core_mod = b.addModule("core", .{
        .root_source_file = b.path("src/core/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const imgdec_dep = b.dependency("ra8_imgdec", .{
        .target = target,
        .optimize = optimize,
    });
    const imgdec_lib = imgdec_dep.artifact("ra8_imgdec");
    const imgdec_mod = imgdec_dep.module("ra8_imgdec");
    const core_artifact = if (target.result.os.tag == .freestanding) "ra8_core" else "ra8_core_zig";
    const core_dep = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    });
    const core_lib = core_dep.artifact(core_artifact);
    const core_mod = core_dep.module("ra8_core");

    const webp_mod = b.addModule("webp", .{
        .root_source_file = b.path("src/webp.zig"),
        .target = target,
        .optimize = optimize,
    });
    webp_mod.addImport("ra8_imgdec", imgdec_mod);
    const arch_lib = b.dependency("ra8_arch", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_arch");
    const mem_lib = b.dependency("ra8_mem", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_mem");

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_webp_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addImport("ra8_core", core_mod);
    library_module.addImport("ra8_imgdec", imgdec_mod);
    library_module.addImport("core", webp_core_mod);
    const library = b.addLibrary(.{
        .name = "webp",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig WebP facade tests");
    const sut_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_webp_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    sut_module.addImport("ra8_core", core_mod);
    sut_module.addImport("ra8_imgdec", imgdec_mod);
    sut_module.addImport("core", webp_core_mod);
    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/ra8_webp_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("ra8_webp_abi", sut_module);
    test_module.link_libc = true;
    test_module.addIncludePath(library.getEmittedIncludeTree());

    const webp_test = b.addTest(.{ .root_module = test_module });

    test_module.linkLibrary(imgdec_lib);
    test_module.linkLibrary(core_lib);
    test_module.linkLibrary(arch_lib);
    test_module.linkLibrary(mem_lib);

    test_step.dependOn(&b.addRunArtifact(webp_test).step);

    const core_test_roots = [_][]const u8{
        "tests/unit_test.zig",
        "tests/golden_test.zig",
        "tests/fuzz_test.zig",
    };
    for (core_test_roots) |root_path| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("webp", webp_core_mod);
        const t = b.addTest(.{ .root_module = test_mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_core = b.createModule(.{
        .root_source_file = b.path("src/core/root.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const arm_lib = b.addLibrary(.{
        .name = "webp_core_m85",
        .linkage = .static,
        .root_module = arm_core,
    });
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step("check-freestanding", "Verify Cortex-M85 thumb-freestanding-eabihf compilation");
    freestanding_step.dependOn(&arm_lib.step);
}
