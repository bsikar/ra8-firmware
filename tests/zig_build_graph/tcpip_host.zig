//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `ra8_ipif` host harness running over the first-party POSIX ThreadX
//! compatibility shim (`libs/fw_rtos/src/posix_runtime.zig`) and NetX Duo.
//! Zero Eclipse ThreadX code is compiled or linked (`RA8FW-1621`).

const std = @import("std");
const workspace = @import("workspace/all.zig");

pub const step_description = "Run the ra8_ipif host harness over posix_runtime and NetX Duo";

pub const vendored_dirs = [_][]const u8{};
pub const vendored_flags = [_][]const u8{
    "-std=gnu11",
    "-D_GNU_SOURCE",
    "-DTX_INCLUDE_USER_DEFINE_FILE",
    "-fno-sanitize=undefined",
};

pub const first_party_sources = [_][]const u8{
    "libs/ra8_tcpip/src/ra8_ipif.zig",
    "libs/ra8_tcpip/tests/host/netx_ipif_harness.zig",
    "libs/fw_rtos/src/posix_runtime.zig",
};
pub const first_party_flags = [_][]const u8{ "-std=c23", "-DTX_INCLUDE_USER_DEFINE_FILE", "-fno-sanitize=undefined" };

pub const include_paths = [_][]const u8{
    "libs/fw_rtos/inc",
    "libs/fw_core/inc",
    "libs/fw_wifi/inc",
};

fn addIpifAndTx(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    fw_core_mod: *std.Build.Module,
    fw_wifi_mod: *std.Build.Module,
    nt_mod: *std.Build.Module,
) struct { ipif: *std.Build.Step.Compile, tx: *std.Build.Step.Compile } {
    const ipif_mod = b.createModule(.{
        .root_source_file = b.path(first_party_sources[0]),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    ipif_mod.addImport("fw_core", fw_core_mod);
    ipif_mod.addImport("fw_wifi", fw_wifi_mod);
    ipif_mod.addImport("net_types", nt_mod);
    const tx_mod = b.createModule(.{
        .root_source_file = b.path(first_party_sources[2]),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    return .{
        .ipif = b.addObject(.{ .name = "ra8_ipif", .root_module = ipif_mod }),
        .tx = b.addObject(.{ .name = "ra8_rtos_posix_runtime", .root_module = tx_mod }),
    };
}

pub fn add(
    b: *std.Build,
    step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    if (target.result.os.tag != .linux) return;
    const root = @import("root");
    if (!comptime @hasDecl(root, "dependencies")) return;

    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    const tcpip_dep = workspace.dependency(b, "ra8_tcpip", dep_args);
    const fw_core_mod = workspace.dependency(b, "fw_core", dep_args).module("fw_core");
    const fw_wifi_mod = workspace.dependency(b, "fw_wifi", dep_args).module("fw_wifi");
    const nt_mod = tcpip_dep.module("net_types");

    const objs = addIpifAndTx(b, target, optimize, fw_core_mod, fw_wifi_mod, nt_mod);

    const module = b.createModule(.{
        .root_source_file = b.path(first_party_sources[1]),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("fw_core", fw_core_mod);
    module.addImport("fw_wifi", fw_wifi_mod);
    module.addImport("net_types", nt_mod);
    module.addObject(objs.ipif);
    module.addObject(objs.tx);
    module.linkLibrary(tcpip_dep.artifact("ra8_tcpip_runtime"));
    module.linkSystemLibrary("pthread", .{});
    module.linkSystemLibrary("m", .{});

    const suite = b.addExecutable(.{
        .name = "netx_ipif_host",
        .root_module = module,
    });
    const run_suite = b.addRunArtifact(suite);
    run_suite.expectExitCode(0);
    step.dependOn(&run_suite.step);
}
