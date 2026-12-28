//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_sdmmc_spi`: the SPI-mode SD card driver core and
//! exported driver entry points.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "pkg", "ra8_sdmmc_spi");
    build_options.addOption(bool, "use_archive_state", false);
    const build_config_mod = build_options.createModule();
    _ = b.addModule("ra8_sdmmc_spi", .{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "build_config", .module = build_config_mod },
        },
        .root_source_file = b.path("src/ra8_sdmmc_spi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi_module = b.createModule(.{
        .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod }, .{ .name = "build_config", .module = build_config_mod } },
        .root_source_file = b.path("src/sdmmc_spi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const driver_test_module = b.createModule(.{
        .root_source_file = b.path("tests/driver.zig"),
        .target = target,
        .optimize = optimize,
    });
    driver_test_module.addImport("abi", abi_module);
    const driver_tests = b.addTest(.{ .root_module = driver_test_module });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("abi", abi_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_driver_tests = b.addRunArtifact(driver_tests);
    const test_step = b.step("test", "Run Zig ra8_sdmmc_spi tests");
    test_step.dependOn(&run_internal_tests.step);
    const inline_stubs_wf = b.addWriteFiles();
    const inline_stubs_src = inline_stubs_wf.add("sdmmc_inline_stubs.zig",
        \\pub export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
        \\pub export fn ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) callconv(.c) void {}
        \\pub export fn ra8_pfs_route_peripheral() callconv(.c) u16 { return 0; }
        \\pub export fn ra8_sci_spi_set_clock() callconv(.c) u16 { return 0; }
        \\pub export fn ra8_sci_spi_xfer() callconv(.c) u16 { return 0; }
        \\pub export fn ra8_pin_interface_default() callconv(.c) ?*const anyopaque { return null; }
        \\pub export fn ra8_sci_spi_init() callconv(.c) u16 { return 0; }
        \\
    );
    const sdmmc_inline_mod = b.createModule(.{
        .imports = &.{ .{ .name = "fw_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod }, .{ .name = "build_config", .module = build_config_mod } },
        .root_source_file = b.path("src/sdmmc_spi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const sdmmc_inline_tests = b.addTest(.{ .root_module = sdmmc_inline_mod });
    sdmmc_inline_tests.root_module.addObject(b.addObject(.{
        .name = "sdmmc_inline_stubs",
        .root_module = b.createModule(.{
            .root_source_file = inline_stubs_src,
            .target = target,
            .optimize = optimize,
        }),
    }));
    test_step.dependOn(&b.addRunArtifact(sdmmc_inline_tests).step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_driver_tests.step);
}
