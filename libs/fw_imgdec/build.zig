//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_imgdec`: installs the static ABI archives and exports
//! the `fw_imgdec`, `codec`, and `stbtt_guard` Zig modules.
//!
//! `fw_arena_carve` and `fw_arena_remaining` are resolved from `fw_mem`. Both are
//! named only in `src/imgdec.zig`; everything under `src/internal`
//! reaches the arena through an injected seam, so the whole of the decision
//! logic is covered by the host suite below.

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

    _ = b.addModule("stbtt_guard", .{
        .root_source_file = b.path("src/ra8_stbtt_guard.zig"),
    });
    const codec_mod = b.addModule("codec", .{
        .root_source_file = b.path("src/codec/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const zig_imgdec_abi_mod = b.createModule(.{
        .root_source_file = b.path("src/imgdec_codec.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    zig_imgdec_abi_mod.addImport("codec", codec_mod);
    const zig_imgdec_obj = b.addObject(.{
        .name = "fw_imgdec_codec_abi",
        .root_module = zig_imgdec_abi_mod,
    });

    const imgdec_mod = b.addModule("fw_imgdec", .{
        .root_source_file = b.path("src/fw_imgdec.zig"),
        .target = target,
        .optimize = optimize,
    });
    imgdec_mod.addImport("fw_mem", mem_mod);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/imgdec.zig"),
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
    library_module.addObject(zig_imgdec_obj);
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_imgdec tests");

    const unit_sources = [_][]const u8{
        "src/internal/sniff.zig",
        "src/internal/dims.zig",
        "src/internal/name.zig",
        "src/internal/scratch.zig",
        "src/ra8_img_arena.zig",
        "src/ra8_stbtt_alloc.zig",
        "src/ra8_stbtt_guard.zig",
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
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_codec_mod = b.createModule(.{
        .root_source_file = b.path("src/codec/root.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    const arm_zig_abi_mod = b.createModule(.{
        .root_source_file = b.path("src/imgdec_codec.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_zig_abi_mod.addImport("codec", arm_codec_mod);
    const arm_zig_obj = b.addObject(.{
        .name = "fw_imgdec_codec_abi_m85",
        .root_module = arm_zig_abi_mod,
    });
    const arm_mem_mod = b.dependency("fw_mem", .{
        .target = arm_target,
        .optimize = .ReleaseSmall,
    }).module("fw_mem");
    const arm_lib_mod = b.createModule(.{
        .root_source_file = b.path("src/imgdec.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_lib_mod.addImport("fw_mem", arm_mem_mod);
    const arm_lib = b.addLibrary(.{
        .name = "fw_imgdec_m85",
        .linkage = .static,
        .root_module = arm_lib_mod,
    });
    arm_lib_mod.addObject(arm_zig_obj);
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step("freestanding-check", "Verify Cortex-M85 thumb-freestanding-eabihf compilation");
    freestanding_step.dependOn(&arm_lib.step);
    const codec_test_roots = [_][]const u8{
        "tests/codec/inflate_test.zig",
        "tests/codec/bmp_test.zig",
        "tests/codec/png_test.zig",
        "tests/codec/jpeg_test.zig",
        "tests/codec/fuzz_test.zig",
        "tests/codec/abi_test.zig",
        "tests/codec/gif_test.zig",
        "tests/codec/adversarial_oom_test.zig",
    };
    const scratch_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/codec/scratch.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    test_step.dependOn(&b.addRunArtifact(scratch_tests).step);
    for ([_][]const u8{ "src/codec/types.zig", "src/codec/pixel.zig", "src/codec/jpeg_idct.zig" }) |codec_src| {
        const cm = b.createModule(.{
            .root_source_file = b.path(codec_src),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = cm })).step);
    }
    for (codec_test_roots) |root_path| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("codec", codec_mod);
        test_mod.addImport("fw_imgdec_codec_abi", zig_imgdec_abi_mod);
        const t = b.addTest(.{ .root_module = test_mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }
}
