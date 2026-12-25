//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `examples/ek_ra8d2/common/c6_camera_server` (RA8FW-1547).
//! Exports host-testable pure Zig modules (`console`, `wav`, `http`) plus the
//! ARM static library (`ra8_c6_camera_server`) implemented in pure Zig.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn installFreestandingLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    np_mod: *std.Build.Module,
    console_mod: *std.Build.Module,
    wav_mod: *std.Build.Module,
    http_mod: *std.Build.Module,
) void {
    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const hal_dep = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize });
    const board_dep = b.dependency("ra8_board_ek_ra8d2", .{ .target = target, .optimize = optimize });
    const lib_mod = b.addModule("c6_camera_server", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    lib_mod.addImport("network_provision", np_mod);
    lib_mod.addImport("console", console_mod);
    lib_mod.addImport("wav", wav_mod);
    lib_mod.addImport("http", http_mod);
    lib_mod.addImport("fw_core", core_dep.module("fw_core"));
    lib_mod.addImport("ra8_hal", hal_dep.module("ra8_hal"));
    lib_mod.addImport("ra8_board", board_dep.module("ra8_board_ek_ra8d2"));
    lib_mod.addImport("ra8_board_ek_ra8d2", board_dep.module("ra8_board_ek_ra8d2"));

    const library = b.addLibrary(.{
        .name = "ra8_c6_camera_server",
        .linkage = .static,
        .root_module = lib_mod,
    });
    library.bundle_compiler_rt = false;
    library.root_module.pic = true;
    b.installArtifact(library);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const np_dep = b.dependency("ra8_net_provision", .{
        .target = target,
        .optimize = optimize,
    });
    const np_mod = np_dep.module("network_provision");

    const console_mod = b.addModule("c6_cam_console", .{
        .root_source_file = b.path("src/console.zig"),
        .target = target,
        .optimize = optimize,
    });
    const wav_mod = b.addModule("c6_cam_wav", .{
        .root_source_file = b.path("src/wav.zig"),
        .target = target,
        .optimize = optimize,
    });
    const http_mod = b.addModule("c6_cam_http", .{
        .root_source_file = b.path("src/http.zig"),
        .target = target,
        .optimize = optimize,
    });
    http_mod.addImport("console", console_mod);

    if (target.result.os.tag == .freestanding) {
        installFreestandingLib(b, target, optimize, np_mod, console_mod, wav_mod, http_mod);
    }

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/camera_server_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("console", console_mod);
    test_mod.addImport("wav", wav_mod);
    test_mod.addImport("http", http_mod);
    const tests = b.addTest(.{ .root_module = test_mod });

    const test_step = b.step("test", "Run Zig c6_camera_server tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
    const console_inline_tests = b.addTest(.{ .root_module = console_mod });
    const wav_inline_tests = b.addTest(.{ .root_module = wav_mod });
    const http_inline_tests = b.addTest(.{ .root_module = http_mod });
    test_step.dependOn(&b.addRunArtifact(console_inline_tests).step);
    test_step.dependOn(&b.addRunArtifact(wav_inline_tests).step);
    test_step.dependOn(&b.addRunArtifact(http_inline_tests).step);
}
