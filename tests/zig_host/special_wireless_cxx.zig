// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Special wireless (c6link, BLE NimBLE, Wi-Fi) and C++ (XML shims, TFLM)
//! host unit-test targets.
//!
//! Mirrors `tests/cmake/tests_c6link.cmake`, `tests/cmake/tests_wifi.cmake`,
//! `tests/cmake/tests_xml.cmake`, and the C++ TFLM targets of
//! `tests/cmake/tests_npu.cmake`.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub fn wireWirelessAndCxx(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    count += wireC6linkAndWifi(b, ctx);
    return count;
}

fn wireC6linkAndWifi(_: *std.Build, _: special.SpecialContext) usize {
    return 0;
}

fn addNimbleIncludes(b: *std.Build, mod: *std.Build.Module, nimble: *std.Build.Dependency) void {
    mod.addSystemIncludePath(b.path("wireless/inc/nimble_host"));
    mod.addSystemIncludePath(b.path("../port/nimble/inc"));
    const subs = [_][]const u8{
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
    for (subs) |sub| mod.addSystemIncludePath(nimble.path(sub));
}

pub fn buildNimbleHostLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    nimble: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    addNimbleIncludes(b, mod, nimble);
    mod.addSystemIncludePath(nimble.path("nimble/host/src"));
    mod.addSystemIncludePath(nimble.path("nimble/host/store/config/src"));

    const flags = &[_][]const u8{
        "-std=gnu23",
        "-DRA8_OFF_TARGET",
        "-DUNIT_TEST",
        "-w",
        "-include",
        "../port/nimble/inc/nimble_port_alloc.h",
    };
    const host_files = fs_glob.globDepBySuffix(
        b,
        nimble,
        "nimble/host/src",
        "",
        ".c",
        &.{"ble_gatts_lcl.c"},
    );
    mod.addCSourceFiles(.{
        .root = nimble.path("nimble/host/src"),
        .files = host_files,
        .flags = flags,
    });
    const extra_files = [_][]const u8{
        "nimble/host/util/src/addr.c",
        "nimble/host/services/bas/src/ble_svc_bas.c",
        "nimble/host/services/dis/src/ble_svc_dis.c",
        "nimble/host/services/gap/src/ble_svc_gap.c",
        "nimble/host/services/gatt/src/ble_svc_gatt.c",
        "nimble/host/store/config/src/ble_store_config.c",
        "nimble/host/store/config/src/ble_store_config_conf.c",
        "nimble/transport/src/monitor.c",
        "nimble/transport/src/transport.c",
        "porting/nimble/src/endian.c",
        "porting/nimble/src/mem.c",
        "porting/nimble/src/nimble_port.c",
        "porting/nimble/src/os_mbuf.c",
        "porting/nimble/src/os_mempool.c",
        "porting/nimble/src/os_msys.c",
    };
    mod.addCSourceFiles(.{
        .root = nimble.path("."),
        .files = &extra_files,
        .flags = flags,
    });
    return b.addLibrary(.{ .name = "nimble_host_test", .linkage = .static, .root_module = mod });
}

fn buildTflmLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    tflm: *std.Build.Dependency,
    flatb: *std.Build.Dependency,
    gemmlowp: *std.Build.Dependency,
    ruy: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_libcpp = true,
        .sanitize_c = .off,
    });
    mod.addSystemIncludePath(tflm.path("."));
    mod.addSystemIncludePath(flatb.path("include"));
    mod.addSystemIncludePath(gemmlowp.path("."));
    mod.addSystemIncludePath(ruy.path("."));
    mod.addCSourceFiles(.{
        .root = tflm.path("."),
        .files = &tflm_lean_sources,
        .flags = &.{
            "-std=c++17",
            "-DTF_LITE_STATIC_MEMORY",
            "-w",
            "-fno-rtti",
            "-fno-exceptions",
            "-fno-threadsafe-statics",
            "-fno-strict-aliasing",
        },
    });
    return b.addLibrary(.{ .name = "tflm_host", .linkage = .static, .root_module = mod });
}
