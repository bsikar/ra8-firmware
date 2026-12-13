//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 build graph for `ra8_zig_npu`:
//! minimal `.tflite` FlatBuffer reader, Ethos-U55 Vela command-stream runner,
//! MMIO register dispatcher, quantized CPU fallback kernels, and C ABI shim.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const pkg_module = b.addModule("ra8_zig_npu", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi_module = b.createModule(.{
        .root_source_file = b.path("src/abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    abi_module.addImport("ra8_zig_npu", pkg_module);

    const library = b.addLibrary(.{
        .name = "ra8_zig_npu",
        .linkage = .static,
        .root_module = abi_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_zig_npu unit, bounds, and parity tests");
    const test_root = b.createModule(.{
        .root_source_file = b.path("tests/root_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_root.addImport("ra8_zig_npu", pkg_module);
    const tests = b.addTest(.{ .root_module = test_root });
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
