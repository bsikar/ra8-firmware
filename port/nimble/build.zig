//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `port/nimble`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const c6link_mod = b.createModule(.{
        .root_source_file = b.path("src/ble_hci_c6link.zig"),
        .target = target,
        .optimize = optimize,
    });
    const c6link_lib = b.addLibrary(.{
        .name = "ra8_nimble_c6link",
        .linkage = .static,
        .root_module = c6link_mod,
    });
    c6link_lib.bundle_compiler_rt = !is_freestanding;
    if (!is_freestanding) {
        c6link_lib.root_module.pic = true;
    }
    b.installArtifact(c6link_lib);

    const with_host_port = b.option(
        bool,
        "with-host-port",
        "Build host off-target static library ra8_nimble_host_port",
    ) orelse false;
    if (with_host_port) {
        installHostPort(b, target, optimize);
    }

    const with_port_archive = b.option(
        bool,
        "with-port-archive",
        "Build target NimBLE/ThreadX port static library ra8_nimble_port for CMake",
    ) orelse false;
    if (with_port_archive) {
        installTargetPortArchive(b, target, optimize);
    }

    const alloc_mod = b.createModule(.{
        .root_source_file = b.path("src/nimble_port_alloc.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/nimble_port_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("nimble_port_alloc", alloc_mod);
    test_mod.addImport("ble_hci_c6link", c6link_mod);
    const unit_tests = b.addTest(.{ .root_module = test_mod });

    const run_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run NimBLE port Zig tests");
    test_step.dependOn(&run_tests.step);
}

fn installHostPort(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const translate_c = b.lazyImport(@This(), "translate_c") orelse return;
    const translate_c_dep = b.lazyDependency("translate_c", .{}) orelse return;

    const nimble_root_opt = b.option([]const u8, "nimble-root", "Path to Apache NimBLE source root");
    const nimble_dep = if (nimble_root_opt == null) b.lazyDependency("nimble", .{}) else null;
    if (nimble_root_opt == null and nimble_dep == null) return;

    const ra8_root_opt = b.option([]const u8, "ra8-root", "Path to ra8-firmware repository root");
    const nimble_host_inc_opt = b.option(
        []const u8,
        "nimble-host-inc",
        "Path to host NPL shim include directory",
    );

    var text: std.ArrayList(u8) = .empty;
    const headers = [_][]const u8{
        "ble_hci_ra8_ble.h",
        "syscfg/syscfg.h",
        "os/os_mbuf.h",
        "nimble/transport.h",
        "ra8_ble.h",
        "ra8_err.h",
    };
    for (headers) |hdr| {
        text.print(b.allocator, "#include \"{s}\"\n", .{hdr}) catch @panic("OOM");
    }
    const translator: translate_c.Translator = .init(translate_c_dep, .{
        .c_source_file = b.addWriteFiles().add("ble_hci_ra8_ble_host_c.h", text.items),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    if (ra8_root_opt) |ra8_root| {
        translator.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ ra8_root, "libs/ra8_core/inc" }) });
        translator.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ ra8_root, "libs/ra8_hal/inc" }) });
    } else {
        translator.addIncludePath(b.path("../../libs/ra8_core/inc"));
        translator.addIncludePath(b.path("../../libs/ra8_hal/inc"));
    }
    if (nimble_host_inc_opt) |nhi| {
        translator.addSystemIncludePath(.{ .cwd_relative = nhi });
    } else if (ra8_root_opt) |ra8_root| {
        translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ ra8_root, "tests/wireless/inc/nimble_host" }) });
    } else {
        translator.addSystemIncludePath(b.path("../../tests/wireless/inc/nimble_host"));
    }
    translator.addSystemIncludePath(b.path("inc"));
    const nimble_inc_subdirs = [_][]const u8{
        "nimble/include",
        "nimble/host/include",
        "nimble/host/services/bas/include",
        "nimble/host/services/dis/include",
        "nimble/host/services/gap/include",
        "nimble/host/services/gatt/include",
        "nimble/host/store/config/include",
        "nimble/host/util/include",
        "nimble/transport/include",
        "porting/nimble/include",
    };
    for (nimble_inc_subdirs) |sub| {
        if (nimble_root_opt) |nr| {
            translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ nr, sub }) });
        } else if (nimble_dep) |nd| {
            translator.addSystemIncludePath(nd.path(sub));
        }
    }
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");

    const host_mod = b.createModule(.{
        .root_source_file = b.path("src/host_port.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    host_mod.addImport("c", translator.mod);

    const host_lib = b.addLibrary(.{
        .name = "ra8_nimble_host_port",
        .linkage = .static,
        .root_module = host_mod,
    });
    host_lib.bundle_compiler_rt = true;
    host_lib.root_module.pic = true;
    b.installArtifact(host_lib);
}

fn installTargetPortArchive(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const translate_c = b.lazyImport(@This(), "translate_c") orelse return;
    const translate_c_dep = b.lazyDependency("translate_c", .{}) orelse return;

    const nimble_root = b.option([]const u8, "nimble-root", "Path to Apache NimBLE source root") orelse
        @panic("-Dnimble-root is required when -Dwith-port-archive=true");
    const threadx_root = b.option([]const u8, "threadx-root", "Path to ThreadX source root") orelse
        @panic("-Dthreadx-root is required when -Dwith-port-archive=true");
    const ra8_root = b.option([]const u8, "ra8-root", "Path to ra8-firmware repository root") orelse
        "../..";
    const gcc_include = b.option([]const u8, "gcc-include", "GCC freestanding include dir") orelse "";
    const libc_include = b.option([]const u8, "libc-include", "Newlib include dir") orelse "";

    const headers = [_][]const u8{
        "ble_hci_ra8_ble.h",
        "nimble_npl_threadx.h",
        "syscfg/syscfg.h",
        "os/os_mbuf.h",
        "nimble/transport.h",
        "ra8_ble.h",
        "ra8_err.h",
        "tx_api.h",
    };
    var text: std.ArrayList(u8) = .empty;
    for (headers) |hdr| {
        text.print(b.allocator, "#include \"{s}\"\n", .{hdr}) catch @panic("OOM");
    }
    const translator: translate_c.Translator = .init(translate_c_dep, .{
        .c_source_file = b.addWriteFiles().add("ra8_nimble_port_c.h", text.items),
        .target = target,
        .optimize = optimize,
        .link_libc = false,
    });
    translator.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ ra8_root, "libs/ra8_core/inc" }) });
    translator.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ ra8_root, "libs/ra8_hal/inc" }) });
    translator.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ ra8_root, "libs/if/inc" }) });
    translator.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ ra8_root, "port/threadx/inc" }) });
    translator.addSystemIncludePath(b.path("inc"));
    const nimble_inc_subdirs = [_][]const u8{
        "nimble/include",
        "nimble/host/include",
        "nimble/host/services/bas/include",
        "nimble/host/services/dis/include",
        "nimble/host/services/gap/include",
        "nimble/host/services/gatt/include",
        "nimble/host/store/config/include",
        "nimble/host/util/include",
        "nimble/transport/include",
        "porting/nimble/include",
    };
    for (nimble_inc_subdirs) |sub| {
        translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ nimble_root, sub }) });
    }
    const tx_inc_subdirs = [_][]const u8{
        "common/inc",
        "ports/cortex_m85/gnu/inc",
    };
    for (tx_inc_subdirs) |sub| {
        translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ threadx_root, sub }) });
    }
    if (gcc_include.len != 0) translator.addSystemIncludePath(.{ .cwd_relative = gcc_include });
    if (libc_include.len != 0) translator.addSystemIncludePath(.{ .cwd_relative = libc_include });
    translator.defineCMacro("RA8_FREESTANDING", "1");
    translator.defineCMacro("RA8_TARGET_BUILD", "1");
    translator.defineCMacro("TX_INCLUDE_USER_DEFINE_FILE", "1");

    const port_mod = b.createModule(.{
        .root_source_file = b.path("src/target_port.zig"),
        .target = target,
        .optimize = optimize,
        .single_threaded = true,
    });
    port_mod.addImport("c", translator.mod);
    const port_lib = b.addLibrary(.{
        .name = "ra8_nimble_port",
        .linkage = .static,
        .root_module = port_mod,
    });
    port_lib.bundle_compiler_rt = false;
    b.installArtifact(port_lib);
}
