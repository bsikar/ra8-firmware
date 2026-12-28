//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding-capable Zig 0.17.0 package implementing a first-party
//! TrueType/OpenType outline parser and scanline glyph rasterizer (`fw_ttf`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const ttf_mod = b.addModule("fw_ttf", .{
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
        .name = "fw_ttf",
        .linkage = .static,
        .root_module = lib_mod,
    });
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    b.installArtifact(lib);

    // Freestanding Cortex-M85 compilation check (zero OS/libc/heap dependencies).
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const arm_lib = b.addLibrary(.{
        .name = "fw_ttf_m85",
        .linkage = .static,
        .root_module = arm_mod,
    });
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step("freestanding-check", "Verify Cortex-M85 thumb-freestanding-eabihf compilation");
    freestanding_step.dependOn(&arm_lib.step);

    const test_step = b.step("test", "Run fw_ttf unit, golden, and fuzz tests");

    const ttf_under_test = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const inline_tests = b.addTest(.{ .root_module = ttf_under_test });
    test_step.dependOn(&b.addRunArtifact(inline_tests).step);

    const Suite = struct {
        root: []const u8,
        needs_fonts: bool,
    };
    const test_suites = [_]Suite{
        .{ .root = "tests/unit.zig", .needs_fonts = false },
        .{ .root = "tests/opentype.zig", .needs_fonts = false },
        .{ .root = "tests/golden.zig", .needs_fonts = true },
        .{ .root = "tests/fuzz.zig", .needs_fonts = true },
    };

    for (test_suites) |suite| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("fw_ttf", ttf_under_test);
        if (suite.needs_fonts) {
            test_mod.addAnonymousImport("ahem_ttf", .{
                .root_source_file = b.path("../../../tests/fixtures/ahem.ttf"),
            });
            test_mod.addAnonymousImport("literata_latin1_ttf", .{
                .root_source_file = b.path("../../os/fw_fonts/literata_latin1.ttf"),
            });
            test_mod.addAnonymousImport("literata_regular_ttf", .{
                .root_source_file = b.path("../../os/fw_fonts/Literata-Regular.ttf"),
            });
            test_mod.addAnonymousImport("ui_sans_ttf", .{
                .root_source_file = b.path("../../os/fw_fonts/RA8UISans/RA8UISans-Regular.ttf"),
            });
        }
        const tests = b.addTest(.{ .root_module = test_mod });
        const run_tests = b.addRunArtifact(tests);
        ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
        test_step.dependOn(&run_tests.step);
    }
    _ = ttf_mod;
}
