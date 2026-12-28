//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding-capable Zig 0.17.0 package implementing bounded-memory
//! RFC 1951 DEFLATE, RFC 1950 zlib, RFC 1952 gzip, IEEE CRC32, Adler32, and
//! streaming ZIP reader/writer (`fw_deflate`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const fw_deflate_mod = b.addModule("fw_deflate", .{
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
        .name = "fw_deflate",
        .linkage = .static,
        .root_module = lib_mod,
    });
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(lib);

    // Freestanding Cortex-M85 compilation check verifying zero OS/libc/heap deps.
    const cortex_m85 = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const probe_mod = b.createModule(.{
        .root_source_file = b.path("src/freestanding_verify.zig"),
        .target = cortex_m85,
        .optimize = .ReleaseSmall,
    });
    const probe_lib = b.addLibrary(.{
        .name = "fw_deflate_freestanding_probe",
        .linkage = .static,
        .root_module = probe_mod,
    });
    probe_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step("freestanding-check", "Compile fw_deflate for Cortex-M85 thumb-freestanding-eabihf");
    freestanding_step.dependOn(&probe_lib.step);

    const test_step = b.step("test", "Run fw_deflate unit, property, and fuzz tests");

    const inline_tests = b.addTest(.{ .root_module = fw_deflate_mod });
    test_step.dependOn(&b.addRunArtifact(inline_tests).step);

    const suite_files = [_][]const u8{
        "tests/checksum.zig",
        "tests/huffman.zig",
        "tests/inflate_deflate.zig",
        "tests/zip.zig",
        "tests/fuzz_malformed.zig",
    };
    for (suite_files) |sf| {
        const tmod = b.createModule(.{
            .root_source_file = b.path(sf),
            .target = target,
            .optimize = optimize,
        });
        tmod.addImport("fw_deflate", fw_deflate_mod);
        const tests = b.addTest(.{ .root_module = tmod });
        const run_tests = b.addRunArtifact(tests);
        ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
        test_step.dependOn(&run_tests.step);
    }
}
