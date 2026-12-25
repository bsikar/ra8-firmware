//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_mem`: the slab allocator, page cache, byte-stream
//! adapter, glyph atlas, tile cache, object-source registry, and init-time
//! bump arena.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const fw_mem_mod = b.addModule("fw_mem", .{
        .root_source_file = b.path("src/fw_mem.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/mem.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "fw_mem",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_mem tests");
    const tests = b.addTest(.{ .root_module = fw_mem_mod });
    test_step.dependOn(&b.addRunArtifact(tests).step);
    const mem_abi_test_mod = b.createModule(.{
        .root_source_file = b.path("src/mem.zig"),
        .target = target,
        .optimize = optimize,
    });
    const mem_abi_tests = b.addTest(.{ .root_module = mem_abi_test_mod });
    test_step.dependOn(&b.addRunArtifact(mem_abi_tests).step);
}
