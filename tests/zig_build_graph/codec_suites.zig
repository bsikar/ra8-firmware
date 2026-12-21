//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root-graph pure-Zig replacement suite wiring and historical SOUP isolate
//! flag definitions kept for parity checks (RA8FW-339, RA8FW-1478).

const std = @import("std");
const workspace = @import("workspace/all.zig");

pub const Slice = struct {
    name: []const u8,
    porting_header: []const u8,
    zig_suite_path: []const u8,
};

pub const slice = Slice{
    .name = "xz_embedded",
    .porting_header = "apps/shared_libs/fw_unarch/inc/xz_config.h",
    .zig_suite_path = "apps/shared_libs/fw_unarch/tests/unarch_xz_test.zig",
};

pub const miniz_common_defines = [_][]const u8{
    "-DMINIZ_NO_STDIO",
    "-DMINIZ_NO_TIME",
    "-DMINIZ_NO_MALLOC",
};

pub const miniz_bare_defines = miniz_common_defines ++ [_][]const u8{
    "-DMINIZ_NO_ARCHIVE_APIS",
};

pub fn addSuite(
    b: *std.Build,
    step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const unarch_dep = workspace.dependency(b, "fw_unarch", .{
        .target = target,
        .optimize = optimize,
    });
    const core_dep = workspace.dependency(b, "fw_core", .{
        .target = target,
        .optimize = optimize,
    });
    const imgdec_dep = workspace.dependency(b, "fw_imgdec", .{
        .target = target,
        .optimize = optimize,
    });
    const module = b.createModule(.{
        .root_source_file = b.path(slice.zig_suite_path),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("fw_core", core_dep.module("fw_core"));
    module.addImport("fw_unarch", unarch_dep.module("fw_unarch"));
    module.addImport("fw_imgdec", imgdec_dep.module("fw_imgdec"));

    const xz_fixture_obj = b.addObject(.{
        .name = "unarch_xz_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("apps/shared_libs/fw_unarch/tests/unarch_xz_fixture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    module.addObject(xz_fixture_obj);

    const suite = b.addTest(.{
        .name = "zig_suite_unarch_xz",
        .root_module = module,
    });
    // The bounded XZ wrapper itself is the unarch_xz archive now (RA8FW-1205:
    // unarch_xz.c is deleted and the wrapper port lives in unarch_xz_abi.zig).
    // It drives the owned vendored xz_embedded decoder archive and calls
    // unarch_xz_pool_install/reset (RA8FW-1204) and unarch_io (unarch_io_abi.zig).
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_xz"));
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_xz_pool"));
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_io"));
    suite.root_module.linkLibrary(imgdec_dep.artifact("fw_imgdec"));
    const core_artifact_name: []const u8 =
        if (target.result.os.tag == .freestanding) "fw_core" else "fw_core_zig";
    suite.root_module.linkLibrary(core_dep.artifact(core_artifact_name));
    suite.root_module.linkLibrary(workspace.dependency(b, "fw_arch_armv8m", .{ .target = target, .optimize = optimize }).artifact("fw_arch_armv8m"));
    suite.root_module.linkLibrary(workspace.dependency(b, "fw_mem", .{ .target = target, .optimize = optimize }).artifact("fw_mem"));

    const run_suite = b.addRunArtifact(suite);
    step.dependOn(&run_suite.step);

    for ([_][]const u8{ "fw_webp", "fw_compress", "fw_reflow" }) |pkg_name| {
        const dep = workspace.dependency(b, pkg_name, .{ .target = target, .optimize = optimize });
        step.dependOn(dep.step("test"));
    }
}

pub fn addParityTests(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    build_graph_mod: *std.Build.Module,
) void {
    const mod = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/codec_suites_test.zig"),
        .target = b.graph.host,
    });
    mod.addImport("build_graph", build_graph_mod);
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
}
