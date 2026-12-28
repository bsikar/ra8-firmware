//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for pure-Zig `fw_tls` (RFC 8446 TLS 1.3 stack, X.509 v3
//! verifier, session facade, and RSIP/software crypto provider; no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    const off_target = b.option(
        bool,
        "off-target",
        "Use the loopback transport stand-in instead of the pure-Zig TLS 1.3 backend",
    ) orelse (target.result.os.tag != .freestanding);

    const build_options = b.addOptions();
    build_options.addOption(bool, "off_target", off_target);
    build_options.addOption([]const u8, "pkg_id", "fw_tls");

    const tls_module = b.addModule("fw_tls", .{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/tls.zig"),
        .target = target,
        .optimize = optimize,
    });
    tls_module.addOptions("build_config", build_options);

    const test_step = b.step("test", "Run consolidated Zig fw_tls unit, vector, and handshake tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tls_module })).step);

    const internal_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/facade.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_mod.addImport("fw_core", core_mod);
    internal_mod.addOptions("build_config", build_options);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = internal_mod })).step);

    const core_test_suites = [_][]const u8{
        "tests/crypto.zig",
        "tests/x509.zig",
        "tests/tls_vectors.zig",
        "tests/handshake.zig",
        "tests/constant_time.zig",
        "tests/wycheproof.zig",
        "tests/mtls.zig",
        "tests/resumption_alpn.zig",
        "tests/hrr_frag.zig",
        "tests/endurance.zig",
        "tests/interop.zig",
    };
    for (core_test_suites) |suite_path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(suite_path),
            .target = target,
            .optimize = optimize,
        });
        mod.addImport("fw_tls", tls_module);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    const crypto_api_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/core/crypto_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    const api_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/crypto_client_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    api_test_mod.addImport("crypto_api", crypto_api_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = api_test_mod })).step);

    const fs_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const fs_opts = b.addOptions();
    fs_opts.addOption(bool, "off_target", false);
    fs_opts.addOption([]const u8, "pkg_id", "fw_tls_fs");
    const fs_core_mod = b.dependency("fw_core", .{ .target = fs_target, .optimize = .ReleaseSmall }).module("fw_core");
    const fs_tls_mod = b.createModule(.{
        .root_source_file = b.path("src/tls.zig"),
        .target = fs_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "fw_core", .module = fs_core_mod }},
    });
    fs_tls_mod.addOptions("build_config", fs_opts);
    const fs_smoke = b.addObject(.{
        .name = "fw_tls_freestanding_smoke",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/freestanding_smoke.zig"),
            .target = fs_target,
            .optimize = .ReleaseSmall,
            .imports = &.{.{ .name = "fw_tls", .module = fs_tls_mod }},
        }),
    });
    const fs_step = b.step("freestanding-check", "Compile fw_tls freestanding Cortex-M85 smoke object");
    fs_step.dependOn(&fs_smoke.step);
}
