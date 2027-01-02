//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_unarch`: Zig read seam, tar walker, gzip decoder,
//! and XZ container decoder.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const imgdec_mod = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize }).module("fw_imgdec");
    const deflate_mod = b.dependency("fw_deflate", .{ .target = target, .optimize = optimize }).module("fw_deflate");
    const fw_xz_mod = b.dependency("fw_xz", .{ .target = target, .optimize = optimize }).module("fw_xz");

    const unarch_mod = b.addModule("fw_unarch", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_imgdec", .module = imgdec_mod },
            .{ .name = "fw_deflate", .module = deflate_mod },
            .{ .name = "fw_xz", .module = fw_xz_mod },
        },
    });
    _ = unarch_mod;

    const test_step = b.step("test", "Run Zig fw_unarch tests");
    const xz_fixture_mod = b.createModule(.{
        .root_source_file = b.path("tests/unarch_xz_fixture.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_roots = [_][]const u8{
        "src/unarch_io.zig",
        "src/unarch_tar.zig",
        "src/unarch_gzip.zig",
        "src/unarch_xz.zig",
    };
    for (test_roots) |root_path| {
        const tm = b.createModule(.{
            .root_source_file = b.path(root_path),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "fw_core", .module = core_mod },
                .{ .name = "fw_imgdec", .module = imgdec_mod },
                .{ .name = "fw_deflate", .module = deflate_mod },
                .{ .name = "fw_xz", .module = fw_xz_mod },
            },
        });
        if (std.mem.eql(u8, root_path, "src/unarch_xz.zig")) {
            tm.addImport("unarch_xz_fixture", xz_fixture_mod);
        }
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tm })).step);
    }
}
