//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_compress`: pure-Zig DEFLATE/zlib compression module
//! backed directly by `fw_deflate`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const fw_deflate_mod = b.dependency("fw_deflate", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_deflate");

    const compress_mod = b.addModule("fw_compress", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    compress_mod.addImport("fw_deflate", fw_deflate_mod);

    const test_step = b.step("test", "Run package tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = compress_mod })).step);
}
