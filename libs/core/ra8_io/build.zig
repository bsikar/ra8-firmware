//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_io`: log sink, streams, I2C/SPI/netif/blockdev
//! backends, VFS namespace, format registry, and compressed VFS stream.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const fw_if_mod = b.dependency("if", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_if");
    const ra8_fs_mod = b.dependency("fw_fs", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_fs");
    const compress_mod = b.dependency("fw_compress", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_compress");
    const sdmmc_mod = b.dependency("ra8_sdmmc_spi", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_sdmmc_spi");
    const usb_pal_mod = b.dependency("ra8_usb_pal", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_usb_pal");
    const net_pal_mod = b.dependency("ra8_net_pal", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_net_pal");
    const io_opts = b.addOptions();
    io_opts.addOption(bool, "has_io_platform", false);
    const io_opts_mod = io_opts.createModule();
    // No unwind tables in a freestanding archive, as in ra8_hal's (RA8FW-571).
    _ = b.addModule("ra8_io", .{
        .root_source_file = b.path("src/ra8_io.zig"),
        .imports = &.{ .{ .name = "io_options", .module = io_opts_mod }, .{ .name = "fw_if", .module = fw_if_mod }, .{ .name = "fw_fs", .module = ra8_fs_mod } },
    });

    const fs_stubs_mod = b.createModule(.{
        .root_source_file = b.path("tests/fs_stubs.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig ra8_io tests");
    const ra8_io_facade_tests = b.addTest(.{ .root_module = b.createModule(.{ .root_source_file = b.path("src/ra8_io.zig"), .target = target, .optimize = optimize, .imports = &.{ .{ .name = "io_options", .module = io_opts_mod }, .{ .name = "fw_if", .module = fw_if_mod }, .{ .name = "fw_fs", .module = ra8_fs_mod }, .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod }, .{ .name = "ra8_usb_pal", .module = usb_pal_mod }, .{ .name = "ra8_net_pal", .module = net_pal_mod }, .{ .name = "fs_stubs", .module = fs_stubs_mod } } }) });
    test_step.dependOn(&b.addRunArtifact(ra8_io_facade_tests).step);
    const roots = [_][]const u8{
        "src/io_hooks.zig",
        "src/ra8_io_log.zig",
        "src/ra8_io_stream_ram.zig",
        "src/ra8_io_stream_uart.zig",
        "src/ra8_io_stream_usbcdc.zig",
        "src/ra8_io_spi_bus.zig",
        "src/ra8_io_spi_bus_spi_b.zig",
        "src/ra8_io_spi_bus_sci_spi.zig",
        "src/blockdev_sdram.zig",
        "src/ra8_io_blockdev_usbmsc.zig",
        "src/ra8_io_i2c_bus_riic.zig",
        "src/ra8_io_i2c_bus_i3c.zig",
        "src/ra8_io_i2c_bus.zig",
        "src/ra8_io_netif.zig",
        "src/ra8_io_netif_net_pal.zig",
        "src/ra8_io_blockdev_sdhi.zig",
        "src/ra8_io_stream_blockdev.zig",
        "src/ra8_io_blockdev_sdspi.zig",
        "src/ra8_io_blockdev_ram.zig",
        "src/ra8_io_blockdev.zig",
        "src/ra8_io_blockdev_mram.zig",
        "src/ra8_io_blockdev_cache.zig",
        "src/ra8_io_blockdev_vsource.zig",
        "src/ra8_io_blockdev_xspi.zig",
        "src/ra8_io_vfs_namespace.zig",
        "src/ra8_io_vfs.zig",
        "src/ra8_io_fsfmt.zig",
        "src/ra8_io_stream.zig",
        "src/drv_bus_adapters.zig",
    };
    for (roots) |path| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "io_options", .module = io_opts_mod },
                .{ .name = "fw_if", .module = fw_if_mod },
                .{ .name = "fw_fs", .module = ra8_fs_mod },
                .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod },
                .{ .name = "ra8_usb_pal", .module = usb_pal_mod },

                .{ .name = "ra8_net_pal", .module = net_pal_mod },
                .{ .name = "fs_stubs", .module = fs_stubs_mod },
            },
        });
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    const vfs_test_under = b.createModule(.{
        .imports = &.{
            .{ .name = "io_options", .module = io_opts_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
            .{ .name = "fw_fs", .module = ra8_fs_mod },
            .{ .name = "fw_compress", .module = compress_mod },
        },
        .root_source_file = b.path("src/ra8_vfs_compress.zig"),
        .target = target,
        .optimize = optimize,
    });
    const vfs_stub_module = b.createModule(.{
        .root_source_file = b.path("teststub/vfs_compress_test_stubs.zig"),
        .target = target,
        .optimize = optimize,
    });
    vfs_test_under.addImport("vfs_stubs", vfs_stub_module);
    vfs_test_under.addImport("fs_stubs", fs_stubs_mod);
    const vfs_test = b.addTest(.{ .root_module = vfs_test_under });
    test_step.dependOn(&b.addRunArtifact(vfs_test).step);
}
