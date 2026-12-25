//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the `fw_wifi` facade; the `test` step covers the
//! lifecycle core, C6Link backend logic, and the
//! exported Wi-Fi facade.
//!
//! No build options: the radio is a caller-supplied vtable on both the host
//! and the target, so nothing about this library is configured at compile
//! time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    _ = b.addModule("fw_wifi", .{
        .root_source_file = b.path("src/fw_wifi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const c6_mod = b.dependency("fw_c6link", .{ .target = target, .optimize = optimize }).module("fw_c6link");

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/wifi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "fw_wifi",
        .linkage = .static,
        .root_module = library_module,
    });
    // Host tests link this archive with the system toolchain, and Rust
    // consumers link it into PIE executables.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    // The ESP32-C6 backend is a separate member of the same archive, so a link
    // pulls it in only when it names the backend. Folded into the facade's
    // object, it made every facade-only link resolve the fw_c6link transport.
    const c6link_backend = b.addObject(.{
        .name = "fw_wifi_c6link",
        .root_module = b.createModule(.{
            .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "fw_c6link", .module = c6_mod } },
            .root_source_file = b.path("src/wifi_c6link.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
        }),
    });
    library.root_module.addObject(c6link_backend);
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/wifi.zig"),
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

    const test_step = b.step("test", "Run Zig fw_wifi tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
    const wifi_types_mod = b.createModule(.{
        .root_source_file = b.path("src/fw_wifi_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    const wifi_facade_mod = b.createModule(.{
        .root_source_file = b.path("src/fw_wifi.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wifi_types_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wifi_facade_mod })).step);
    const wifi_log_fixture_obj = b.addObject(.{
        .name = "fw_wifi_inline_log_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/log_fixture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const wifi_inline_mod = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/wifi.zig"),
        .target = target,
        .optimize = optimize,
    });
    wifi_inline_mod.addObject(wifi_log_fixture_obj);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wifi_inline_mod })).step);
}
