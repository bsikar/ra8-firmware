//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `ra8_imgdec`. CMake consumes the
//! installed static library through the unchanged headers in `inc/`.
//!
//! The archive leaves two symbols unresolved, `ra8_arena_carve` and
//! `ra8_arena_remaining`, which the ring below still provides in C. Both are
//! named only in `src/ra8_imgdec_abi.zig`; everything under `src/internal`
//! reaches the arena through an injected seam, so the whole of the decision
//! logic is covered by the host suite below.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const stb_hdr_wf = b.addNamedWriteFiles("stb_image_headers");
    const stb_h = stb_hdr_wf.addCopyFile(b.path("inc/stb_image.h.in"), "stb_image.h");

    const mem_mod = b.dependency("ra8_mem", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_mem");

    _ = b.addModule("stbtt_guard", .{
        .root_source_file = b.path("src/ra8_stbtt_guard.zig"),
    });
    const codec_mod = b.addModule("codec", .{
        .root_source_file = b.path("src/codec/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const zig_imgdec_abi_mod = b.createModule(.{
        .root_source_file = b.path("src/ra8_zig_imgdec_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    zig_imgdec_abi_mod.addImport("codec", codec_mod);
    const zig_imgdec_obj = b.addObject(.{
        .name = "ra8_zig_imgdec_abi",
        .root_module = zig_imgdec_abi_mod,
    });

    const imgdec_mod = b.addModule("ra8_imgdec", .{
        .root_source_file = b.path("src/ra8_imgdec.zig"),
        .target = target,
        .optimize = optimize,
    });
    imgdec_mod.addImport("ra8_mem", mem_mod);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_imgdec_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addImport("ra8_mem", mem_mod);
    const library = b.addLibrary(.{
        .name = "ra8_imgdec",
        .linkage = .static,
        .root_module = library_module,
    });
    library_module.addObject(zig_imgdec_obj);
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const stb_specs = [_]struct { name: []const u8, mod: []const u8, src: []const u8 }{
        .{ .name = "ra8_zig_imgdec_stb", .mod = "stb_image_compat", .src = "src/codec/stb_image_compat.zig" },
        .{ .name = "ra8_zig_imgdec_stb_residual", .mod = "stb_image_residual_compat", .src = "src/codec/stb_image_residual_compat.zig" },
    };
    for (stb_specs) |spec| {
        const stb_mod = b.addModule(spec.mod, .{
            .root_source_file = b.path(spec.src),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        stb_mod.addImport("ra8_zig_imgdec", codec_mod);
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

    const test_step = b.step("test", "Run Zig ra8_imgdec tests");

    const units = [_]struct { name: []const u8, source: []const u8, root: []const u8 }{
        .{ .name = "sniff", .source = "src/internal/sniff.zig", .root = "tests/sniff_test.zig" },
        .{ .name = "dims", .source = "src/internal/dims.zig", .root = "tests/dims_test.zig" },
        .{ .name = "name", .source = "src/internal/name.zig", .root = "tests/name_test.zig" },
        .{ .name = "scratch", .source = "src/internal/scratch.zig", .root = "tests/scratch_test.zig" },
        // RA8FW-1238: the stb allocator hooks, exported from the archive root.
        .{ .name = "hooks", .source = "src/ra8_img_arena.zig", .root = "tests/arena_test.zig" },
        // RA8FW-1239: the stb_truetype allocator hooks, exported from the archive root.
        .{ .name = "stbtt_alloc", .source = "src/ra8_stbtt_alloc.zig", .root = "tests/stbtt_alloc_test.zig" },
        // RA8FW-1240: the sfnt table-directory guard, exported from the
        // archive root so the reflow driver, epub and the fuzz harness
        // resolve it from this archive.
        .{ .name = "stbtt_guard", .source = "src/ra8_stbtt_guard.zig", .root = "tests/stbtt_guard_test.zig" },
        .{ .name = "fabric", .source = "src/internal/fabric.zig", .root = "tests/fabric_test.zig" },
        .{ .name = "mux", .source = "src/internal/mux.zig", .root = "tests/mux_test.zig" },
        .{ .name = "vocab", .source = "src/internal/abi.zig", .root = "tests/abi_test.zig" },
    };
    for (units) |unit| {
        const under_test = b.createModule(.{
            .root_source_file = b.path(unit.source),
            .target = target,
            .optimize = optimize,
        });
        const test_module = b.createModule(.{
            .root_source_file = b.path(unit.root),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport(unit.name, under_test);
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
        .root_source_file = b.path("src/ra8_zig_imgdec_abi.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_zig_abi_mod.addImport("codec", arm_codec_mod);
    const arm_zig_obj = b.addObject(.{
        .name = "ra8_zig_imgdec_abi_m85",
        .root_module = arm_zig_abi_mod,
    });
    const arm_mem_mod = b.dependency("ra8_mem", .{
        .target = arm_target,
        .optimize = .ReleaseSmall,
    }).module("ra8_mem");
    const arm_lib_mod = b.createModule(.{
        .root_source_file = b.path("src/ra8_imgdec_abi.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_lib_mod.addImport("ra8_mem", arm_mem_mod);
    const arm_lib = b.addLibrary(.{
        .name = "ra8_imgdec_m85",
        .linkage = .static,
        .root_module = arm_lib_mod,
    });
    arm_lib_mod.addObject(arm_zig_obj);
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step("freestanding-check", "Verify Cortex-M85 thumb-freestanding-eabihf compilation");
    freestanding_step.dependOn(&arm_lib.step);
    const arm_stb = b.createModule(.{
        .root_source_file = b.path("src/codec/stb_image_compat.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_stb.addImport("ra8_zig_imgdec", arm_codec_mod);
    const arm_stb_lib = b.addLibrary(.{
        .name = "ra8_zig_imgdec_stb_m85",
        .linkage = .static,
        .root_module = arm_stb,
    });
    arm_stb_lib.bundle_compiler_rt = false;
    freestanding_step.dependOn(&arm_stb_lib.step);

    const codec_test_roots = [_][]const u8{
        "tests/codec/scratch_test.zig",
        "tests/codec/inflate_test.zig",
        "tests/codec/bmp_test.zig",
        "tests/codec/png_test.zig",
        "tests/codec/jpeg_test.zig",
        "tests/codec/fuzz_test.zig",
        "tests/codec/abi_test.zig",
        "tests/codec/gif_test.zig",
    };
    for (codec_test_roots) |root_path| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("codec", codec_mod);
        test_mod.addImport("ra8_zig_imgdec_abi", zig_imgdec_abi_mod);
        const t = b.addTest(.{ .root_module = test_mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }
}
