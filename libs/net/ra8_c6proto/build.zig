//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig `ra8_c6proto` package:
//!   - ESP-Hosted SPI framing & fixed-schema RPC protobuf codec (`ra8_c6proto`)
//!   - Board-agnostic `SPI_B` host transport & HCI/TCP/UDP socket bridge
//!   - Unified Zig RA8D2 ESP-Hosted port (`esp_port`)
//!   - Shared ThreadX ABI types module (`tx_types`) for `ra8_c6proto`, `ra8_ble_host`, `ra8_tcpip`

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn registerFreestandingCheck(b: *std.Build) void {
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const err_mod = b.dependency("fw_core", .{ .target = cm85_target, .optimize = .ReleaseSmall }).module("err");
    const ra8_regs_mod = b.dependency("ra8_hal", .{ .target = cm85_target, .optimize = .ReleaseSmall }).module("ra8_regs");
    const c6proto_dep = b.dependency("fw_c6link", .{ .target = cm85_target, .optimize = .ReleaseSmall }).module("c6proto");

    const tx_opts = b.addOptions();
    tx_opts.addOption(u8, "rtos_backend", 0);
    const plat_opts = b.addOptions();
    plat_opts.addOption(bool, "has_platform", false);

    const tx_types_mod = b.createModule(.{
        .root_source_file = b.path("src/tx_types.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    tx_types_mod.addOptions("tx_types_options", tx_opts);

    const rpc_types_mod = b.createModule(.{
        .root_source_file = b.path("src/rpc_types.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });

    const fs_root_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "c6proto", .module = c6proto_dep },
            .{ .name = "rpc_types", .module = rpc_types_mod },
            .{ .name = "err", .module = err_mod },
            .{ .name = "ra8_regs", .module = ra8_regs_mod },
            .{ .name = "tx_types", .module = tx_types_mod },
            .{ .name = "c6proto_options", .module = plat_opts.createModule() },
        },
    });

    const witness_src = b.addWriteFiles().add("ra8_c6proto_cm85_witness.zig",
        \\const c6 = @import("ra8_c6proto");
        \\var g_hal: c6.spi_host.Ra8SpiBHal = undefined;
        \\var g_bridge: c6.spi_socket_bridge.SpiSocketBridge = undefined;
        \\export fn ra8_c6proto_cm85_witness() callconv(.c) u32 {
        \\    g_hal = c6.spi_host.Ra8SpiBHal.init(.{
        \\        .channel = 1,
        \\        .pins = .{
        \\            .cipo = c6.spi_host.encodePin(6, 1),
        \\            .copi = c6.spi_host.encodePin(6, 2),
        \\            .sck = c6.spi_host.encodePin(6, 3),
        \\            .cs = c6.spi_host.encodePin(6, 4),
        \\            .handshake = c6.spi_host.encodePin(6, 5),
        \\            .data_ready = c6.spi_host.encodePin(6, 7),
        \\            .reset = c6.spi_host.encodePin(6, 8),
        \\            .boot = c6.spi_host.encodePin(6, 9),
        \\        },
        \\    }) catch return 1;
        \\    g_hal.open() catch return 2;
        \\    g_bridge = c6.spi_socket_bridge.SpiSocketBridge.init(g_hal.busHal());
        \\    g_bridge.openSocket(0, .tcp_stream) catch return 3;
        \\    _ = g_bridge.poll() catch return 4;
        \\    return g_bridge.transport.stats.transactions;
        \\}
        \\
    );
    const witness_mod = b.createModule(.{
        .root_source_file = witness_src,
        .target = cm85_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "ra8_c6proto", .module = fs_root_mod }},
    });

    const fs_step = b.step(
        "freestanding-check",
        "Verify freestanding Cortex-M85 thumb-freestanding-eabihf compilation of ra8_c6proto",
    );
    fs_step.dependOn(&b.addObject(.{ .name = "ra8_c6proto_cm85_check", .root_module = fs_root_mod }).step);
    fs_step.dependOn(&b.addObject(.{ .name = "ra8_c6proto_cm85_witness", .root_module = witness_mod }).step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const err_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("err");
    const ra8_regs_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_regs");
    const c6proto_dep = b.dependency("fw_c6link", .{ .target = target, .optimize = optimize }).module("c6proto");

    const tx_opts = b.addOptions();
    tx_opts.addOption(u8, "rtos_backend", 0);
    const plat_opts = b.addOptions();
    plat_opts.addOption(bool, "has_platform", false);
    const tx_types_mod = b.addModule("tx_types", .{
        .root_source_file = b.path("src/tx_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    tx_types_mod.addOptions("tx_types_options", tx_opts);

    const rpc_types_mod = b.addModule("rpc_types", .{
        .root_source_file = b.path("src/rpc_types.zig"),
        .target = target,
        .optimize = optimize,
    });

    const root_mod = b.addModule("ra8_c6proto", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "c6proto", .module = c6proto_dep },
            .{ .name = "rpc_types", .module = rpc_types_mod },
            .{ .name = "err", .module = err_mod },
            .{ .name = "ra8_regs", .module = ra8_regs_mod },
            .{ .name = "tx_types", .module = tx_types_mod },
            .{ .name = "c6proto_options", .module = plat_opts.createModule() },
        },
    });

    const test_step = b.step("test", "Run ra8_c6proto RPC codec, fuzz, and ESP-Hosted unit tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "unit", .root_module = root_mod })).step);

    registerFreestandingCheck(b);
}
