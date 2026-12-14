//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `if_ra8_uart`, the RA8 SCI_B UART adapter behind the
//! neutral `fw_if_uart` port.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const fw_if_api_mod = b.dependency("if", .{ .target = target, .optimize = optimize }).module("fw_if_api");
    const ra8_hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");

    const err = b.createModule(.{
        .root_source_file = b.path("src/err.zig"),
        .target = target,
        .optimize = optimize,
    });
    const adapter = b.createModule(.{
        .root_source_file = b.path("src/internal/uart_adapter.zig"),
        .target = target,
        .optimize = optimize,
    });
    adapter.addImport("err", err);

    const abi = b.createModule(.{
        .imports = &.{ .{ .name = "fw_if_api", .module = fw_if_api_mod }, .{ .name = "ra8_hal", .module = ra8_hal_mod } },
        .root_source_file = b.path("src/uart_ra8_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi.addImport("err", err);
    abi.addImport("uart_adapter", adapter);

    const root_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_module.addImport("uart_ra8_abi", abi);

    const test_step = b.step("test", "Run Zig if_ra8_uart tests");
    const adapter_test = b.createModule(.{
        .root_source_file = b.path("tests/uart_adapter_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    adapter_test.addImport("err", err);
    adapter_test.addImport("uart_adapter", adapter);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = adapter_test })).step);

    const library = b.addLibrary(.{
        .name = "if_ra8_uart",
        .linkage = .static,
        .root_module = root_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.root_module.pic = true;
    b.installArtifact(library);
}
