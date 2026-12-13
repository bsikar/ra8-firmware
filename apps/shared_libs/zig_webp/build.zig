//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 WebP (VP8 / VP8L / VP8X / ALPH) decoder
//! with bounded caller-supplied scratch arena and zero dynamic heap allocation.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const webp_mod = b.addModule("zig_webp", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib = b.addLibrary(.{
        .name = "zig_webp",
        .linkage = .static,
        .root_module = webp_mod,
    });
    b.installArtifact(lib);

    const test_step = b.step("test", "Run zig_webp unit, golden, and fuzz tests");

    const test_files = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "unit", .path = "tests/unit_test.zig" },
        .{ .name = "golden", .path = "tests/golden_test.zig" },
        .{ .name = "fuzz", .path = "tests/fuzz_test.zig" },
    };

    for (test_files) |tf| {
        const tmod = b.createModule(.{
            .root_source_file = b.path(tf.path),
            .target = target,
            .optimize = optimize,
        });
        tmod.addImport("zig_webp", webp_mod);
        const t = b.addTest(.{
            .name = tf.name,
            .root_module = tmod,
        });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    const freestanding_step = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 and Cortex-M33 static library builds",
    );
    const arm_cpus = [_]struct { name: []const u8, model: *const std.Target.Cpu.Model }{
        .{ .name = "cortex_m85", .model = &std.Target.arm.cpu.cortex_m85 },
        .{ .name = "cortex_m33", .model = &std.Target.arm.cpu.cortex_m33 },
    };
    for (arm_cpus) |cpu_cfg| {
        const resolved = b.resolveTargetQuery(.{
            .cpu_arch = .thumb,
            .os_tag = .freestanding,
            .abi = .eabihf,
            .cpu_model = .{ .explicit = cpu_cfg.model },
        });
        const arm_mod = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = resolved,
            .optimize = .ReleaseSmall,
        });
        const arm_lib = b.addLibrary(.{
            .name = b.fmt("zig_webp_{s}", .{cpu_cfg.name}),
            .linkage = .static,
            .root_module = arm_mod,
        });
        freestanding_step.dependOn(&arm_lib.step);
    }
}
