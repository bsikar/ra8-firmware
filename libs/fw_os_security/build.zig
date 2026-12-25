//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_os_security`: zero-dependency pure-Zig TrustZone-aware
//! key-slot policy manager, Ed25519 + SHA-256 `.fwapp` and OTA verifier, and
//! dual-copy CRC-32 + Ed25519-signed boot manifest library.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const module = b.addModule("fw_os_security", .{
        .root_source_file = b.path("src/root.zig"),
    });

    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const test_step = b.step("test", "Run Zig fw_os_security host unit tests");

    const unit_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_module })).step);

    const test_roots = [_][]const u8{
        "tests/keystore_test.zig",
        "tests/fwapp_verify_test.zig",
        "tests/secure_boot_meta_test.zig",
        "tests/phase2_security_test.zig",
        "tests/phase3_security_test.zig",
        "tests/phase4_security_test.zig",
    };
    for (test_roots) |root| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "fw_os_security", .module = module },
            },
        });
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    // Freestanding Cortex-M85 compile check ensuring zero heap/libc dependencies.
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_obj = b.addObject(.{
        .name = "fw_os_security_m85_check",
        .root_module = m85_mod,
    });
    const check_step = b.step("freestanding-check", "Compile-check fw_os_security for freestanding Cortex-M85");
    check_step.dependOn(&m85_obj.step);
}
