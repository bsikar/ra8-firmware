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

    const mem_mod = b.dependency("ra8_mem", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_mem");

    _ = b.addModule("stbtt_guard", .{
        .root_source_file = b.path("src/ra8_stbtt_guard.zig"),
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
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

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
}
