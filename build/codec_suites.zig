//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root-graph pure-Zig codec test suite wiring (`zig build test-codecs`).

const std = @import("std");
const workspace = @import("workspace/all.zig");

pub const Slice = struct {
    name: []const u8,
    zig_suite_path: []const u8,
};

pub const slice = Slice{
    .name = "xz_embedded",
    .zig_suite_path = "libs/codecs/fw_unarch/tests/unarch_xz.zig",
};

pub fn addSuite(
    b: *std.Build,
    step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const opts: workspace.Options = .{ .target = target, .optimize = optimize };
    const unarch_dep = workspace.dependency(b, "fw_unarch", opts);
    const core_dep = workspace.dependency(b, "fw_core", opts);
    const imgdec_dep = workspace.dependency(b, "fw_imgdec", opts);
    const module = b.createModule(.{
        .root_source_file = b.path(slice.zig_suite_path),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .imports = &.{
            .{ .name = "fw_core", .module = core_dep.module("fw_core") },
            .{ .name = "fw_unarch", .module = unarch_dep.module("fw_unarch") },
            .{ .name = "fw_imgdec", .module = imgdec_dep.module("fw_imgdec") },
        },
    });
    module.addObject(b.addObject(.{
        .name = "unarch_xz_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("libs/codecs/fw_unarch/tests/unarch_xz_fixture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    }));

    const suite = b.addTest(.{ .name = "zig_suite_unarch_xz", .root_module = module });
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_xz"));
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_xz_pool"));
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_io"));
    suite.root_module.linkLibrary(imgdec_dep.artifact("fw_imgdec"));
    suite.root_module.linkLibrary(core_dep.artifact(if (target.result.os.tag == .freestanding) "fw_core" else "fw_core_zig"));
    suite.root_module.linkLibrary(workspace.dependency(b, "fw_arch_armv8m", opts).artifact("fw_arch_armv8m"));
    suite.root_module.linkLibrary(workspace.dependency(b, "fw_mem", opts).artifact("fw_mem"));
    step.dependOn(&b.addRunArtifact(suite).step);

    for ([_][]const u8{ "fw_webp", "fw_compress" }) |pkg_name| {
        step.dependOn(workspace.dependency(b, pkg_name, opts).step("test"));
    }
}

pub fn addParityTests(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    build_graph_mod: *std.Build.Module,
) void {
    const mod = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/codec_suites.zig"),
        .target = b.graph.host,
        .imports = &.{.{ .name = "build_graph", .module = build_graph_mod }},
    });
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
}
