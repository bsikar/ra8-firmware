//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig `ra8_c6proto` package:
//!   - ESP-Hosted SPI framing & fixed-schema RPC protobuf codec (`ra8_c6proto`)
//!   - Unified pure-Zig RA8D2 ESP-Hosted port (`esp_port`)
//!   - Shared ThreadX ABI types module (`tx_types`) for `ra8_c6proto`, `ra8_ble_host`, `ra8_tcpip`

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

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

    const rpc_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/rpc_codec.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_c6proto", .module = root_mod }},
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "rpc_codec", .root_module = rpc_test_mod })).step);

    const fuzz_mod = b.createModule(.{
        .root_source_file = b.path("tests/fuzz.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_c6proto", .module = root_mod }},
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "fuzz", .root_module = fuzz_mod })).step);

    const esp_unit_mod = b.createModule(.{
        .root_source_file = b.path("tests/esp_hosted_unit.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_c6proto", .module = root_mod }},
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "esp_hosted_unit", .root_module = esp_unit_mod })).step);
}
