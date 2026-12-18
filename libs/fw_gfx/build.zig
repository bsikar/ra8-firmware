//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the `fw_gfx` rasteriser: installs the static ABI archive
//! (including the bundled 8x16 font descriptor `fw_gfx_font_8x16`) and
//! exports the `fw_gfx` Zig module.
//!
//! No build options: nothing in this cluster is configured at compile time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    _ = b.addModule("fw_gfx", .{
        .root_source_file = b.path("src/fw_gfx.zig"),
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/fw_gfx_abi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "fw_gfx",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    // Split functions and data so --gc-sections can discard unused Zig code
    // from the single-object archive in firmware images.
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.root_module.pic = true;
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .root_source_file = b.path("src/fw_gfx_abi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const tone_module = b.createModule(.{
        .root_source_file = b.path("src/internal/tone.zig"),
        .target = target,
        .optimize = optimize,
    });

    const tone_tests = b.addTest(.{ .root_module = tone_module });

    const dither_module = b.createModule(.{
        .root_source_file = b.path("src/internal/dither.zig"),
        .target = target,
        .optimize = optimize,
    });

    const dither_tests = b.addTest(.{ .root_module = dither_module });

    const font_module = b.createModule(.{
        .root_source_file = b.path("src/fw_gfx_font_abi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const font_tests = b.addTest(.{ .root_module = font_module });

    const text_implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/text.zig"),
        .target = target,
        .optimize = optimize,
    });
    const text_tests = b.addTest(.{ .root_module = text_implementation_module });

    const bind_module = b.createModule(.{
        .root_source_file = b.path("src/internal/bind.zig"),
        .target = target,
        .optimize = optimize,
    });

    const bind_tests = b.addTest(.{ .root_module = bind_module });

    const surface_module = b.createModule(.{
        .root_source_file = b.path("src/fw_gfx.zig"),
        .target = target,
        .optimize = optimize,
    });
    const surface_test_module = b.createModule(.{
        .root_source_file = b.path("tests/surface_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    surface_test_module.addImport("fw_gfx", surface_module);
    const surface_tests = b.addTest(.{ .root_module = surface_test_module });

    const eink_surface_test_module = b.createModule(.{
        .root_source_file = b.path("tests/eink_surface_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    eink_surface_test_module.addImport("fw_gfx", surface_module);
    const eink_surface_tests = b.addTest(.{ .root_module = eink_surface_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_tone_tests = b.addRunArtifact(tone_tests);
    const run_dither_tests = b.addRunArtifact(dither_tests);
    const run_bind_tests = b.addRunArtifact(bind_tests);
    const run_text_tests = b.addRunArtifact(text_tests);
    const run_font_tests = b.addRunArtifact(font_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = b.step("test", "Run Zig fw_gfx tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_tone_tests.step);
    test_step.dependOn(&run_dither_tests.step);
    test_step.dependOn(&run_bind_tests.step);
    test_step.dependOn(&run_text_tests.step);
    test_step.dependOn(&run_font_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&b.addRunArtifact(surface_tests).step);
    test_step.dependOn(&b.addRunArtifact(eink_surface_tests).step);
    addArmEinkCheck(b, test_step);
}

fn addArmEinkCheck(b: *std.Build, test_step: *std.Build.Step) void {
    const arm = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_obj = b.addObject(.{
        .name = "fw_gfx_eink_arm",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/internal/eink_surface.zig"),
            .target = arm,
            .optimize = .small,
        }),
    });
    test_step.dependOn(&arm_obj.step);
}
