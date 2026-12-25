//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_keyboard`: installs the static ABI archive, exports
//! `fw_keyboard_core`, and runs layout core and exported API tests.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;

    const core_dep = pb.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const core_mod = core_dep.module("fw_core");
    const ui_core_mod = pb.dependency("fw_ui", .{ .target = target, .optimize = optimize }).module("core");

    const core_kbd_mod = pb.addModule("core", .{
        .root_source_file = pb.path("src/fw_keyboard_core.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_ui_core", .module = ui_core_mod },
        },
    });
    _ = pb.addModule("fw_keyboard", .{
        .root_source_file = pb.path("src/fw_keyboard_core.zig"),
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_ui_core", .module = ui_core_mod },
        },
    });

    const library_module = b.createModule(.{
        .root_source_file = pb.path("src/fw_keyboard.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "core", .module = core_kbd_mod },
        },
    });

    const library = pb.addLibrary(.{
        .name = "fw_keyboard",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const implementation_module = b.createModule(.{
        .root_source_file = pb.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = core_kbd_mod;

    const internal_test_module = b.createModule(.{
        .root_source_file = pb.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = pb.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    abi_test_module.addImport("abi_symbols", library_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const test_step = pb.addStep("test", "Run Zig fw_keyboard tests");
    const core_inline_tests = b.addTest(.{ .root_module = implementation_module });
    test_step.dependOn(&b.addRunArtifact(core_inline_tests).step);
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
}
