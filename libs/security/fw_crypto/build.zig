//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for pure-Zig `fw_crypto` (imports `fw_tls` directly; no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const tls_mod = b.dependency("fw_tls", .{ .target = target, .optimize = optimize }).module("fw_tls");

    const off_target = b.option(
        bool,
        "off-target",
        "Use the software crypto stand-ins instead of the on-target PSA backend",
    ) orelse (target.result.os.tag != .freestanding);

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);

    const root_mod = b.addModule("fw_crypto", .{
        .root_source_file = b.path("src/fw_crypto.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_tls", .module = tls_mod }},
    });
    root_mod.addOptions("build_config", build_options);

    const test_step = b.step("test", "Run Zig fw_crypto tests");
    const facade_module = b.createModule(.{
        .root_source_file = b.path("src/internal/facade.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_tls", .module = tls_mod }},
    });
    facade_module.addOptions("build_config", build_options);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = facade_module })).step);

    // Also compile-check on-target backend_psa (off_target = false) directly against fw_tls.crypto_api!
    const on_target_opts = b.addOptions();
    on_target_opts.addOption(bool, "off_target", false);
    const on_target_mod = b.createModule(.{
        .root_source_file = b.path("src/fw_crypto.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_tls", .module = tls_mod }},
    });
    on_target_mod.addOptions("build_config", on_target_opts);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = on_target_mod })).step);
}
