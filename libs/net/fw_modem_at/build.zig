//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_modem_at`: pure-Zig AT-command line accumulator,
//! classifier table, and URC dispatcher (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    const library_module = b.addModule("fw_modem_at", .{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/modem_at.zig"),
        .target = target,
        .optimize = optimize,
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", library_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const inline_stubs_wf = b.addWriteFiles();
    const inline_stubs_src = inline_stubs_wf.add("modem_at_inline_stubs.zig",
        \\pub export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
        \\
    );
    const modem_inline_mod = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/modem_at.zig"),
        .target = target,
        .optimize = optimize,
    });
    const modem_inline_tests = b.addTest(.{ .root_module = modem_inline_mod });
    modem_inline_tests.root_module.addObject(b.addObject(.{
        .name = "modem_at_inline_stubs",
        .root_module = b.createModule(.{
            .root_source_file = inline_stubs_src,
            .target = target,
            .optimize = optimize,
        }),
    }));

    const test_step = b.step("test", "Run Zig fw_modem_at tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(modem_inline_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
}
