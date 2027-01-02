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

    const test_step = b.step("test", "Run Zig fw_mem tests");
    const tests = b.addTest(.{ .root_module = fw_mem_mod });
    test_step.dependOn(&b.addRunArtifact(tests).step);
    const mem_facade_test_mod = b.createModule(.{
        .root_source_file = b.path("src/mem.zig"),
        .target = target,
        .optimize = optimize,
    });
    const mem_facade_tests = b.addTest(.{ .root_module = mem_facade_test_mod });
    test_step.dependOn(&b.addRunArtifact(mem_facade_tests).step);
}
