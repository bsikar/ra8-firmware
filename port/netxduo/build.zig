//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `port/netxduo` Zig middleware glue:
//! - CMake ARM object artifacts (`obj/nx_ether_driver_ra8_eth.o`,
//!   `obj/nx_ether_driver_c6.o`, `obj/ra8_ipif.o`, `obj/ra8_ipif_wifi.o`)
//!   when `-Dnetxduo-root=...` and `-Dthreadx-root=...` are supplied
//! - Native unit tests (`zig build test`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const ArmUnit = struct {
    name: []const u8,
    source: []const u8,
    headers: []const u8,
    extra_inc: []const []const u8,
};

fn addCrossObject(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    unit: ArmUnit,
    netxduo_root: []const u8,
    threadx_root: []const u8,
    gcc_inc: ?[]const u8,
    libc_inc: ?[]const u8,
) void {
    const header = b.addWriteFiles().add(b.fmt("{s}_c.h", .{unit.name}), unit.headers);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = false,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    translator.defineCMacro("RA8_FREESTANDING", "1");
    translator.defineCMacro("TX_INCLUDE_USER_DEFINE_FILE", "1");

    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("../threadx/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_core/inc"));
    for (unit.extra_inc) |dir| translator.addIncludePath(b.path(dir));
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ netxduo_root, "common/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ netxduo_root, "crypto_libraries/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ netxduo_root, "nx_secure/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ netxduo_root, "ports/cortex_m85/gnu/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ netxduo_root, "addons/dhcp" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ threadx_root, "common/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ threadx_root, "ports/cortex_m85/gnu/inc" }) });
    if (gcc_inc) |dir| translator.addSystemIncludePath(.{ .cwd_relative = dir });
    if (libc_inc) |dir| translator.addSystemIncludePath(.{ .cwd_relative = dir });

    const mod = b.createModule(.{
        .root_source_file = b.path(unit.source),
        .target = target,
        .optimize = optimize,
        .single_threaded = true,
    });
    mod.addImport("c", translator.mod);
    const obj = b.addObject(.{ .name = unit.name, .root_module = mod });
    obj.bundle_compiler_rt = false;
    obj.link_function_sections = true;
    obj.link_data_sections = true;
    b.getInstallStep().dependOn(&b.addInstallFile(obj.getEmittedBin(), b.fmt("obj/{s}.o", .{unit.name})).step);
}

fn addHostNetifTranslator(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) *std.Build.Module {
    const header = b.addWriteFiles().add("netif_host_c.h",
        \\#include "nx_ether_driver_netif.h"
        \\#include "tx_api.h"
        \\#include "nx_arp.h"
        \\#include "nx_ip.h"
        \\#include "nx_rarp.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_net_pal.h"
        \\
    );
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    translator.addIncludePath(b.path("tests/host/stubs"));
    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("../../libs/ra8_core/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_io/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_net_pal/inc"));
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const netxduo_root = b.option([]const u8, "netxduo-root", "Path to vendored NetX Duo package");
    const threadx_root = b.option([]const u8, "threadx-root", "Path to vendored ThreadX package");
    const gcc_inc = b.option([]const u8, "gcc-inc", "Compiler builtin include dir for translate-c");
    const libc_inc = b.option([]const u8, "libc-inc", "Target newlib include dir for translate-c");

    if (netxduo_root != null and threadx_root != null) {
        const units = [_]ArmUnit{
            .{
                .name = "nx_ether_driver_ra8_eth",
                .source = "src/nx_ether_driver_ra8_eth.zig",
                .headers =
                \\#include "nx_ether_driver_ra8_eth.h"
                \\#include "nx_api.h"
                \\#include "nx_arp.h"
                \\#include "nx_ip.h"
                \\#include "nx_rarp.h"
                \\#include "ra8_attributes.h"
                \\#include "ra8_err.h"
                \\#include "ra8_eth.h"
                \\#include "tx_api.h"
                \\
                ,
                .extra_inc = &.{"../../libs/ra8_hal/inc"},
            },
            .{
                .name = "nx_ether_driver_c6",
                .source = "src/nx_ether_driver_c6.zig",
                .headers =
                \\#include "nx_ether_driver_c6.h"
                \\#include "nx_api.h"
                \\#include "nx_arp.h"
                \\#include "nx_ip.h"
                \\#include "nx_rarp.h"
                \\#include "ra8_attributes.h"
                \\#include "ra8_c6link.h"
                \\#include "ra8_esp_hosted_port.h"
                \\#include "tx_api.h"
                \\
                ,
                .extra_inc = &.{ "../../libs/ra8_c6link/inc", "../../port/esp-hosted/inc" },
            },
            .{
                .name = "ra8_ipif",
                .source = "src/ra8_ipif.zig",
                .headers = "#include \"ra8_ipif.h\"\n",
                .extra_inc = &.{"../../libs/ra8_wifi/inc"},
            },
            .{
                .name = "ra8_ipif_wifi",
                .source = "src/ra8_ipif_wifi.zig",
                .headers = "#include \"ra8_ipif_wifi.h\"\n",
                .extra_inc = &.{ "../../libs/ra8_wifi/inc", "../../libs/ra8_c6link/inc" },
            },
        };
        for (units) |unit| {
            addCrossObject(b, target, optimize, unit, netxduo_root.?, threadx_root.?, gcc_inc, libc_inc);
        }
    }

    const test_step = b.step("test", "Run port/netxduo host unit tests");
    const host_c = addHostNetifTranslator(b, target, optimize);
    const netif_mod = b.createModule(.{
        .root_source_file = b.path("src/nx_ether_driver_netif.zig"),
        .target = target,
        .optimize = optimize,
    });
    netif_mod.addImport("c", host_c);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/host/nx_ether_driver_netif_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    const glue_c6_mod = b.createModule(.{
        .root_source_file = b.path("src/nx_ether_driver_netif_glue_c6.zig"),
        .target = target,
        .optimize = optimize,
    });
    glue_c6_mod.addImport("c", host_c);
    const glue_net_pal_mod = b.createModule(.{
        .root_source_file = b.path("src/nx_ether_driver_netif_glue_net_pal.zig"),
        .target = target,
        .optimize = optimize,
    });
    glue_net_pal_mod.addImport("c", host_c);

    test_mod.addImport("c", host_c);
    test_mod.addImport("nx_ether_driver_netif", netif_mod);
    test_mod.addImport("glue_c6", glue_c6_mod);
    test_mod.addImport("glue_net_pal", glue_net_pal_mod);
    const test_exe = b.addTest(.{ .root_module = test_mod });
    test_step.dependOn(&b.addRunArtifact(test_exe).step);
}
