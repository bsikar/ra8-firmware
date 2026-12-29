//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 build graph for `fw_npu`:
//! minimal `.tflite` FlatBuffer reader, Ethos-U55 Vela command-stream runner,
//! MMIO register dispatcher, quantized CPU fallback kernels, and zero-alloc facade (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const vela_module = b.addModule("npu_vela", .{
        .root_source_file = b.path("src/vela.zig"),
    });

    const pkg_module = b.addModule("fw_npu", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "npu_vela", .module = vela_module },
        },
    });

    const abi_module = b.createModule(.{
        .root_source_file = b.path("src/fw_npu.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    abi_module.addImport("fw_npu", pkg_module);

    // Freestanding Cortex-M85 compilation proof (zero heap, zero OS dependency).
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .os_tag = .freestanding,
        .abi = .eabihf,
    });
    const m85_pkg = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "npu_vela", .module = vela_module },
        },
    });
    const m85_abi = b.createModule(.{
        .root_source_file = b.path("src/fw_npu.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    m85_abi.addImport("fw_npu", m85_pkg);
    const m85_lib = b.addLibrary(.{
        .name = "fw_npu_m85",
        .linkage = .static,
        .root_module = m85_abi,
    });
    m85_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 (thumbv8.1m) static archive compilation",
    );
    freestanding_step.dependOn(&m85_lib.step);

    // Host unit, bounds, and TFLM/Vela parity test suites.
    const conv_vela_model = b.createModule(.{
        .root_source_file = b.path("../../../tools/vela/generated/ra8_npu_model_conv_int8_vela.zig"),
        .target = target,
        .optimize = optimize,
    });
    const conv_vela_golden = b.createModule(.{
        .root_source_file = b.path("../../../tools/vela/generated/conv_int8_vela_golden.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fb_builder_mod = b.createModule(.{
        .root_source_file = b.path("tests/fb_builder.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_npu unit, bounds, and parity tests");
    const test_suites = [_]struct {
        root: []const u8,
        needs_pkg: bool = false,
        needs_fb_builder: bool = false,
        needs_vela: bool = false,
    }{
        .{ .root = "src/mmio.zig" },
        .{ .root = "src/tflite.zig", .needs_fb_builder = true },
        .{ .root = "src/vela.zig", .needs_vela = true },
        .{ .root = "src/ops.zig", .needs_fb_builder = true },
        .{ .root = "src/fw_npu.zig", .needs_pkg = true, .needs_fb_builder = true, .needs_vela = true },
    };
    for (test_suites) |suite| {
        const mod = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
        });
        if (suite.needs_pkg) {
            mod.addImport("fw_npu", pkg_module);
        }
        if (suite.needs_fb_builder) {
            mod.addImport("fb_builder", fb_builder_mod);
        }
        if (suite.needs_vela) {
            mod.addImport("conv_int8_vela_model", conv_vela_model);
            mod.addImport("conv_int8_vela_golden", conv_vela_golden);
        }
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }
}
