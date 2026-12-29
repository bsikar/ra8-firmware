//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_keyboard`: pure-Zig keyboard layout module and tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const ui_core_mod = b.dependency("fw_ui", .{ .target = target, .optimize = optimize }).module("core");

    const core_kbd_mod = b.addModule("core", .{
        .root_source_file = b.path("src/fw_keyboard_core.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_ui_core", .module = ui_core_mod }},
    });
    const kbd_mod = b.addModule("fw_keyboard", .{
        .root_source_file = b.path("src/fw_keyboard.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "core", .module = core_kbd_mod }},
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_ui_core", .module = ui_core_mod }},
    });

    const test_step = b.step("test", "Run Zig fw_keyboard tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = implementation_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = kbd_mod })).step);
}
