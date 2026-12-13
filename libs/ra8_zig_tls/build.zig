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

    const root_mod = b.addModule("ra8_zig_tls", .{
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
    const unit_tests = b.addTest(.{
        .root_module = root_mod,
    });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);
}
