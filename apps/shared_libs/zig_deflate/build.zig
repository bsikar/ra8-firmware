//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding-capable Zig 0.17.0 package implementing bounded-memory
//! RFC 1951 DEFLATE (stored, fixed, dynamic Huffman), RFC 1950 zlib, RFC 1952 gzip,
//! IEEE CRC32, Adler32, and streaming ZIP reader/writer to retire miniz (RA8FW-1605).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const zig_deflate_mod = b.addModule("zig_deflate", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const lib = b.addLibrary(.{
        .name = "zig_deflate",
        .linkage = .static,
        .root_module = lib_mod,
    });
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(lib);

    // Freestanding Cortex-M85 compilation check verifying zero OS/libc/heap deps.
    const cortex_m85 = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabi,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const probe_mod = b.createModule(.{
        .root_source_file = b.path("src/freestanding_verify.zig"),
        .target = cortex_m85,
        .optimize = .ReleaseSmall,
    });
    const probe_lib = b.addLibrary(.{
        .name = "zig_deflate_freestanding_probe",
        .linkage = .static,
        .root_module = probe_mod,
    });
    probe_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "freestanding-check",
        "Compile all zig_deflate modules for thumb-freestanding-eabi (Cortex-M85)",
    );
    freestanding_step.dependOn(&b.addInstallArtifact(probe_lib, .{}).step);

    const test_step = b.step("test", "Run all zig_deflate unit, roundtrip, ZIP, and fuzz tests");

    const test_suites = [_][]const u8{
        "tests/checksum_test.zig",
        "tests/huffman_test.zig",
        "tests/inflate_deflate_test.zig",
        "tests/zip_test.zig",
        "tests/fuzz_malformed_test.zig",
    };

    for (test_suites) |suite_path| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(suite_path),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("zig_deflate", zig_deflate_mod);
        const unit_tests = b.addTest(.{ .root_module = test_mod });
        const run_tests = b.addRunArtifact(unit_tests);
        test_step.dependOn(&run_tests.step);
    }
}
