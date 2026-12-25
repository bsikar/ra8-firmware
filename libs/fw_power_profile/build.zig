//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_power_profile`: the power-profile accumulator core and
//! exported exported API.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    _ = b.addModule("fw_power_profile", .{
        .root_source_file = b.path("src/internal/root.zig"),
    });

    const library = b.addLibrary(.{
        .name = "fw_power_profile",
        .linkage = .static,
        .root_module = b.createModule(.{
            .imports = &.{.{ .name = "fw_core", .module = core_mod }},
            .root_source_file = b.path("src/fw_power_profile.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    // The host C/C++ test executables are linked by the system toolchain, so
    // bundle Zig's runtime helpers into the archive they consume.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    // Rust ABI consumers use PIE executables through the system linker.
    library.root_module.pic = true;
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/fw_power_profile.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const inline_stubs_wf = b.addWriteFiles();
    const inline_stubs_src = inline_stubs_wf.add("power_profile_inline_stubs.zig",
        \\pub export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
        \\
    );
    const abi_inline_mod = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/fw_power_profile.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_inline_tests = b.addTest(.{ .root_module = abi_inline_mod });
    abi_inline_tests.root_module.addObject(b.addObject(.{
        .name = "power_profile_inline_stubs",
        .root_module = b.createModule(.{
            .root_source_file = inline_stubs_src,
            .target = target,
            .optimize = optimize,
        }),
    }));

    const test_step = b.step("test", "Run Zig fw_power_profile tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&b.addRunArtifact(abi_inline_tests).step);
    test_step.dependOn(&run_abi_tests.step);
}
