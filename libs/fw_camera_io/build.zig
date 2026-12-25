//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the `fw_camera_io` streaming bridge.
//!
//! No build options. The two link-time seams, `fw_camera_codec_encode` and
//! `ra8_io_stream_write`, stay unresolved in the archive and are supplied by
//! `fw_camera` and `ra8_io`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const cam_mod = b.dependency("fw_camera", .{ .target = target, .optimize = optimize }).module("fw_camera");
    const fw_if_mod = b.dependency("if", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_if");

    _ = b.addModule("fw_camera_io", .{
        .root_source_file = b.path("src/fw_camera_io.zig"),
    });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_camera", .module = cam_mod }},
        .root_source_file = b.path("src/fw_camera_stream.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addImport("fw_if", fw_if_mod);
    const library = b.addLibrary(.{
        .name = "fw_camera_io",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    // The ABI test root defines both seams itself, so the membrane's exported
    // entry point is driven end to end rather than mocked.
    const bridge_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_camera", .module = cam_mod }},
        .root_source_file = b.path("src/fw_camera_stream.zig"),
        .target = target,
        .optimize = optimize,
    });
    bridge_module.addImport("fw_if", fw_if_mod);
    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("bridge", bridge_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const fw_camera_io_inline = b.createModule(.{
        .root_source_file = b.path("src/fw_camera_io.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_step = b.step("test", "Run Zig fw_camera_io tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = fw_camera_io_inline })).step);
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
