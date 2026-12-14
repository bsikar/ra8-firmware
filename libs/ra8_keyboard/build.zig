//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `ra8_keyboard`. CMake consumes the
//! installed static library through the unchanged `inc/ra8_keyboard.h` C ABI;
//! the `test` step covers the layout core and the ABI membrane.
//!
//! There is no build option here, deliberately: the C translation unit this
//! replaces took no `-D` of its own.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_dep = b.dependency("ra8_core", .{ .target = target, .optimize = optimize });
    const core_mod = core_dep.module("ra8_core");
    const ui_core_mod = b.dependency("ra8_ui", .{ .target = target, .optimize = optimize }).module("core");

    const core_kbd_mod = b.addModule("core", .{
        .root_source_file = b.path("src/ra8_keyboard_core.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "ra8_core", .module = core_mod },
            .{ .name = "ra8_ui_core", .module = ui_core_mod },
        },
    });
    _ = b.addModule("ra8_keyboard", .{
        .root_source_file = b.path("src/ra8_keyboard_core.zig"),
        .imports = &.{
            .{ .name = "ra8_core", .module = core_mod },
            .{ .name = "ra8_ui_core", .module = ui_core_mod },
        },
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_keyboard_abi.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "core", .module = core_kbd_mod },
        },
    });

    const library = b.addLibrary(.{
        .name = "ra8_keyboard",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = core_kbd_mod;

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    abi_test_module.addImport("abi_symbols", library_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = b.step("test", "Run Zig ra8_keyboard tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
