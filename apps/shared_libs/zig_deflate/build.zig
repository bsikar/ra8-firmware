//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding-capable Zig 0.17.0 package implementing bounded-memory
//! RFC 1951 DEFLATE, RFC 1950 zlib, RFC 1952 gzip, IEEE CRC32, Adler32,
//! streaming ZIP reader/writer, and clean-room miniz C-ABI compat (RA8FW-1605).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const miniz_hdr_wf = b.addNamedWriteFiles("miniz_headers");
    const miniz_h = miniz_hdr_wf.addCopyFile(b.path("inc/miniz.h.in"), "miniz.h");
    _ = miniz_h;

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

    const compat_specs = [_]struct { name: []const u8, mod_name: []const u8, root: []const u8 }{
        .{ .name = "zig_deflate_miniz_core", .mod_name = "miniz_compat_core", .root = "src/miniz_compat_core.zig" },
        .{ .name = "zig_deflate_miniz", .mod_name = "miniz_compat_archive", .root = "src/miniz_compat_archive.zig" },
    };
    for (compat_specs) |spec| {
        const cmod = b.addModule(spec.mod_name, .{
            .root_source_file = b.path(spec.root),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        cmod.addImport("zig_deflate", zig_deflate_mod);
        if (target.result.os.tag != .freestanding) cmod.link_libc = true;
        const clib = b.addLibrary(.{
            .name = spec.name,
            .linkage = .static,
            .root_module = cmod,
        });
        clib.bundle_compiler_rt = clib.root_module.resolved_target.?.result.os.tag != .freestanding;
        clib.link_function_sections = true;
        clib.link_data_sections = true;
        clib.installHeadersDirectory(miniz_hdr_wf.getDirectory(), "", .{});
        b.installArtifact(clib);
    }

    // Freestanding Cortex-M85 compilation check verifying zero OS/libc/heap deps.
    const cortex_m85 = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const free_deflate_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cortex_m85,
        .optimize = .ReleaseSmall,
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
    const free_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/miniz_compat_archive.zig"),
        .target = cortex_m85,
        .optimize = .ReleaseSmall,
    });
    free_compat_mod.addImport("zig_deflate", free_deflate_mod);
    const free_compat_lib = b.addLibrary(.{
        .name = "zig_deflate_miniz_freestanding",
        .linkage = .static,
        .root_module = free_compat_mod,
    });
    free_compat_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "freestanding-check",
        "Compile all zig_deflate modules for thumb-freestanding-eabihf (Cortex-M85)",
    );
    freestanding_step.dependOn(&b.addInstallArtifact(probe_lib, .{}).step);
    freestanding_step.dependOn(&b.addInstallArtifact(free_compat_lib, .{}).step);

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

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("src/miniz_compat_archive.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_mod.addImport("zig_deflate", zig_deflate_mod);
    if (target.result.os.tag != .freestanding) compat_mod.link_libc = true;
    const compat_lib = b.addLibrary(.{
        .name = "zig_deflate_miniz_testlib",
        .linkage = .static,
        .root_module = compat_mod,
    });
    const compat_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/miniz_compat_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    compat_test_mod.addIncludePath(b.path("inc"));
    compat_test_mod.linkLibrary(compat_lib);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = compat_test_mod })).step);
}
