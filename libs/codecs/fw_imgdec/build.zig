//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_imgdec`: pure-Zig image decoder fabric, mux, scratch
//! bump allocator, header sniff/dims, and PNG/JPEG/BMP/GIF codecs.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const mem_mod = b.dependency("fw_mem", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_mem");

    const codec_mod = b.addModule("codec", .{
        .root_source_file = b.path("src/codec/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const imgdec_mod = b.addModule("fw_imgdec", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    imgdec_mod.addImport("fw_mem", mem_mod);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addImport("fw_mem", mem_mod);
    const library = b.addLibrary(.{
        .name = "fw_imgdec",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = target.result.os.tag != .freestanding;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_imgdec tests");

    const unit_sources = [_][]const u8{
        "src/internal/sniff.zig",
        "src/internal/dims.zig",
        "src/internal/name.zig",
        "src/internal/scratch.zig",
        "src/internal/fabric.zig",
        "src/internal/mux.zig",
        "src/internal/types.zig",
    };
    for (unit_sources) |source| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(source),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_module })).step);
    }

    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_mem_mod = b.dependency("fw_mem", .{
        .target = arm_target,
        .optimize = .ReleaseSmall,
    }).module("fw_mem");
    const arm_lib_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_lib_mod.addImport("fw_mem", arm_mem_mod);
    const arm_lib = b.addLibrary(.{
        .name = "fw_imgdec_m85",
        .linkage = .static,
        .root_module = arm_lib_mod,
    });
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step("freestanding-check", "Verify Cortex-M85 thumb-freestanding-eabihf compilation");
    freestanding_step.dependOn(&arm_lib.step);

    const codec_test_roots = [_][]const u8{
        "tests/codec/inflate.zig",
        "tests/codec/bmp.zig",
        "tests/codec/png.zig",
        "tests/codec/jpeg.zig",
        "tests/codec/gif.zig",
        "tests/codec/abi.zig",
        "tests/codec/adversarial_oom.zig",
        "tests/codec/fuzz.zig",
    };
    const backend_mod = b.createModule(.{
        .root_source_file = b.path("src/imgdec_codec.zig"),
        .target = target,
        .optimize = optimize,
    });
    for (codec_test_roots) |root_path| {
        const tm = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
        });
        if (std.mem.eql(u8, root_path, "tests/codec/abi.zig")) {
            tm.addImport("fw_imgdec_codec_abi", backend_mod);
        } else {
            tm.addImport("codec", codec_mod);
        }
        const tests = b.addTest(.{ .root_module = tm });
        const run_tests = b.addRunArtifact(tests);
        ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
        test_step.dependOn(&run_tests.step);
    }

    const codec_inline = [_][]const u8{
        "src/codec/types.zig",
        "src/codec/scratch.zig",
        "src/codec/pixel.zig",
        "src/codec/jpeg_idct.zig",
    };
    for (codec_inline) |src_path| {
        const tm = b.createModule(.{
            .root_source_file = b.path(src_path),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tm })).step);
    }
}
