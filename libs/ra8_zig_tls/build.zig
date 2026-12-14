//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package providing:
//!   - Unified crypto provider trait (`std.crypto` + `ra8_hal` RSIP/TRNG hooks)
//!   - Strict zero-allocation ASN.1 DER + X.509 v3 certificate chain verifier
//!   - Bounded-buffer RFC 8446 TLS 1.3 client & test server state machines

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const root_mod = b.addModule("ra8_zig_tls", .{
        .imports = &.{ .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib = b.addLibrary(.{
        .name = "ra8_zig_tls",
        .linkage = .static,
        .root_module = root_mod,
    });
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(lib);

    const test_step = b.step("test", "Run ra8_zig_tls unit, vector, and handshake tests");
    const root_tests = b.addTest(.{ .root_module = root_mod });
    test_step.dependOn(&b.addRunArtifact(root_tests).step);

    const test_suites = [_][]const u8{
        "tests/crypto_test.zig",
        "tests/x509_test.zig",
        "tests/tls_vectors_test.zig",
        "tests/handshake_test.zig",
    };

    for (test_suites) |suite_path| {
        const mod = b.createModule(.{
            .root_source_file = b.path(suite_path),
            .target = target,
            .optimize = optimize,
        });
        mod.addImport("ra8_zig_tls", root_mod);
        const t = b.addTest(.{ .root_module = mod });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    // Freestanding Cortex-M85 compile gate (forces full codegen with zero heap/OS).
    const freestanding_step = b.step("freestanding-check", "Verify freestanding thumb-freestanding-eabihf Cortex-M85 codegen");
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_hal_mod = b.dependency("ra8_hal", .{ .target = m85_target, .optimize = .ReleaseSmall }).module("ra8_hal");
    const m85_root_mod = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_hal", .module = m85_hal_mod } },
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_smoke_mod = b.createModule(.{
        .root_source_file = b.path("tests/freestanding_smoke.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    m85_smoke_mod.addImport("ra8_zig_tls", m85_root_mod);
    const m85_obj = b.addObject(.{
        .name = "ra8_zig_tls_m85_smoke",
        .root_module = m85_smoke_mod,
    });
    freestanding_step.dependOn(&m85_obj.step);
}
