//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 PDF 1.7/2.0 & DjVu engine (`fw_pdf`,
//! RA8FW-1760..1770).
//!
//! Zero heap allocation, zero C/libc dependencies, bounded-RAM grayscale band
//! rendering targeting Cortex-M85 (`thumb-freestanding-eabihf`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const pdf_mod = b.addModule("fw_pdf", .{
        .root_source_file = b.path("src/root.zig"),
    });

    const lib_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = b.addLibrary(.{
        .name = "fw_pdf",
        .linkage = .static,
        .root_module = lib_module,
    });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);

    // Freestanding Cortex-M85 compile check (zero heap / zero OS).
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
        .name = "fw_pdf_freestanding",
        .linkage = .static,
        .root_module = freestanding_mod,
    });
    freestanding_lib.link_function_sections = true;
    freestanding_lib.link_data_sections = true;
    freestanding_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "check-freestanding",
        "Compile fw_pdf for thumb-freestanding-eabihf (cortex_m85)",
    );
    freestanding_step.dependOn(&freestanding_lib.step);

    const test_step = b.step("test", "Run fw_pdf unit, conformance, DjVu, and fuzz tests");
    const inline_test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const inline_tests = b.addTest(.{ .root_module = inline_test_mod });
    const run_inline_tests = b.addRunArtifact(inline_tests);
    ra8_build.configureHostTestRun(b, test_step, inline_tests, run_inline_tests);
    test_step.dependOn(&run_inline_tests.step);

    const test_roots = [_][]const u8{
        "tests/core_test.zig",
        "tests/render_test.zig",
        "tests/fuzz_test.zig",
    };

    for (test_roots) |root_path| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("fw_pdf", pdf_mod);
        const tests = b.addTest(.{ .root_module = test_mod });
        const run_tests = b.addRunArtifact(tests);
        ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
        test_step.dependOn(&run_tests.step);
    }
}
