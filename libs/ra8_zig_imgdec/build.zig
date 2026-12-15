//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 image decoder package (`ra8_zig_imgdec`)
//! implementing BMP, PNG (all filters + Adam7 + inflate + palette/alpha), and
//! baseline + progressive JPEG over a bounded caller-supplied scratch arena.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const stb_hdr_wf = b.addNamedWriteFiles("stb_image_headers");
    const stb_h = stb_hdr_wf.addCopyFile(b.path("inc/stb_image.h.in"), "stb_image.h");

    const imgdec_mod = b.addModule("ra8_zig_imgdec", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi_mod = b.createModule(.{
        .root_source_file = b.path("src/imgdec_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    abi_mod.addImport("ra8_zig_imgdec", imgdec_mod);

    const library = b.addLibrary(.{
        .name = "ra8_zig_imgdec",
        .linkage = .static,
        .root_module = abi_mod,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(stb_hdr_wf.getDirectory(), "", .{});
    b.installArtifact(library);

    const stb_specs = [_]struct { name: []const u8, mod: []const u8, src: []const u8 }{
        .{ .name = "ra8_zig_imgdec_stb", .mod = "stb_image_compat", .src = "src/stb_image_compat.zig" },
        .{ .name = "ra8_zig_imgdec_stb_residual", .mod = "stb_image_residual_compat", .src = "src/stb_image_residual_compat.zig" },
    };
    for (stb_specs) |spec| {
        const stb_mod = b.addModule(spec.mod, .{
            .root_source_file = b.path(spec.src),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        stb_mod.addImport("ra8_zig_imgdec", imgdec_mod);
        const stb_lib = b.addLibrary(.{
            .name = spec.name,
            .linkage = .static,
            .root_module = stb_mod,
        });
        stb_lib.bundle_compiler_rt = stb_lib.root_module.resolved_target.?.result.os.tag != .freestanding;
        stb_lib.link_function_sections = true;
        stb_lib.link_data_sections = true;
        stb_lib.installHeader(stb_h, "stb_image.h");
        b.installArtifact(stb_lib);
    }

    // Freestanding Cortex-M85 compile verification step
    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_imgdec = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const arm_abi = b.createModule(.{
        .root_source_file = b.path("src/imgdec_abi.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_abi.addImport("ra8_zig_imgdec", arm_imgdec);
    const arm_lib = b.addLibrary(.{
        .name = "ra8_zig_imgdec_m85",
        .linkage = .static,
        .root_module = arm_abi,
    });
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step("freestanding-check", "Verify Cortex-M85 thumb-freestanding-eabihf compilation");
    freestanding_step.dependOn(&arm_lib.step);
    const arm_stb = b.createModule(.{
        .root_source_file = b.path("src/stb_image_compat.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_stb.addImport("ra8_zig_imgdec", arm_imgdec);
    const arm_stb_lib = b.addLibrary(.{
        .name = "ra8_zig_imgdec_stb_m85",
        .linkage = .static,
        .root_module = arm_stb,
    });
    arm_stb_lib.bundle_compiler_rt = false;
    freestanding_step.dependOn(&arm_stb_lib.step);

    const test_step = b.step("test", "Run ra8_zig_imgdec unit, corruption, and fuzz tests");

    const test_roots = [_][]const u8{
        "tests/scratch_test.zig",
        "tests/inflate_test.zig",
        "tests/bmp_test.zig",
        "tests/png_test.zig",
        "tests/jpeg_test.zig",
        "tests/fuzz_test.zig",
        "tests/abi_test.zig",
        "tests/gif_test.zig",
    };

    for (test_roots) |root_path| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("ra8_zig_imgdec", imgdec_mod);
        test_mod.addImport("ra8_zig_imgdec_abi", abi_mod);
        const t = b.addTest(.{ .root_module = test_mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }
}
