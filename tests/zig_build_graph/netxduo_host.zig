//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `ra8_ipif` host harness running over the first-party POSIX ThreadX
//! compatibility shim (`libs/ra8_zig_rtos/src/tx_compat_posix.zig`) and NetX Duo.
//! Zero Eclipse ThreadX code is compiled or linked (`RA8FW-1621`).

const std = @import("std");
const pkg_path = @import("pkg_path.zig");

pub const step_description = "Run the ra8_ipif host harness over tx_compat_posix and NetX Duo";

pub const vendored_dirs = [_][]const u8{};
pub const vendored_flags = [_][]const u8{
    "-std=gnu11",
    "-D_GNU_SOURCE",
    "-DTX_INCLUDE_USER_DEFINE_FILE",
    "-fno-sanitize=undefined",
};

pub const first_party_sources = [_][]const u8{
    "libs/ra8_zig_tcpip/src/ra8_ipif.zig",
    "libs/ra8_zig_tcpip/tests/host/netx_ipif_harness.zig",
    "libs/ra8_zig_rtos/src/tx_compat_posix.zig",
};
pub const first_party_flags = [_][]const u8{ "-std=c23", "-DTX_INCLUDE_USER_DEFINE_FILE", "-fno-sanitize=undefined" };

pub const include_paths = [_][]const u8{
    "libs/ra8_zig_rtos/inc",
    "libs/ra8_core/inc",
    "libs/ra8_wifi/inc",
};

fn cBasenames(b: *std.Build, dir_path: []const u8) []const []const u8 {
    var dir = pkg_path.openDir(b, dir_path) orelse return &.{};
    defer dir.close(b.graph.io);

    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (it.next(b.graph.io) catch |err| {
        std.debug.panic("ra8: cannot walk '{s}': {s}", .{ dir_path, @errorName(err) });
    }) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.endsWith(u8, entry.name, ".c")) continue;
        names.append(b.allocator, b.dupe(entry.name)) catch @panic("OOM");
    }
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lessThan(_: void, a: []const u8, c: []const u8) bool {
            return std.mem.lessThan(u8, a, c);
        }
    }.lessThan);
    return names.items;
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
    const translate_c = b.lazyImport(@This(), "translate_c") orelse return;
    const translate_c_dep = b.lazyDependency("translate_c", .{}) orelse return;

    const c_header = b.addWriteFiles().add("netxduo_host_c.h",
        \\#include <stdio.h>
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "tx_api.h"
        \\#include "nx_api.h"
        \\#include "nxd_dhcp_client.h"
        \\#include "ra8_ipif.h"
        \\
    );
    const translator: translate_c.Translator = .init(translate_c_dep, .{
        .c_source_file = c_header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    translator.defineCMacro("TX_INCLUDE_USER_DEFINE_FILE", "1");
    const tcpip_dep = b.dependency("ra8_zig_tcpip", .{
        .target = target,
        .optimize = optimize,
    });
    const tcpip_hdr_dir = tcpip_dep.namedWriteFiles("tcpip_headers").getDirectory();
    translator.addIncludePath(tcpip_hdr_dir);
    for (include_paths) |include_path| {
        translator.addIncludePath(pkg_path.lazy(b, include_path));
    }

    const ipif_mod = b.createModule(.{
        .root_source_file = b.path(first_party_sources[0]),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    ipif_mod.addImport("c", translator.mod);
    const ipif_obj = b.addObject(.{
        .name = "ra8_ipif",
        .root_module = ipif_mod,
    });

    const tx_mod = b.createModule(.{
        .root_source_file = b.path(first_party_sources[2]),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const tx_obj = b.addObject(.{
        .name = "ra8_tx_compat_posix",
        .root_module = tx_mod,
    });

    const module = b.createModule(.{
        .root_source_file = b.path(first_party_sources[1]),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("c", translator.mod);
    module.addObject(ipif_obj);
    module.addObject(tx_obj);
    module.addIncludePath(tcpip_hdr_dir);
    for (include_paths) |include_path| {
        module.addIncludePath(pkg_path.lazy(b, include_path));
    }
    for (vendored_dirs) |dir| {
        module.addCSourceFiles(.{
            .root = pkg_path.lazy(b, dir),
            .files = cBasenames(b, dir),
            .flags = &vendored_flags,
        });
    }
    module.linkLibrary(tcpip_dep.artifact("ra8_zig_tcpip_compat"));
    module.linkSystemLibrary("pthread", .{});
    module.linkSystemLibrary("m", .{});

    const suite = b.addExecutable(.{
        .name = "c_suite_netx_ipif_host",
        .root_module = module,
    });
    const run_suite = b.addRunArtifact(suite);
    run_suite.expectExitCode(0);
    step.dependOn(&run_suite.step);
}
