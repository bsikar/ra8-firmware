//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `examples/ek_ra8d2/common/c6_camera_server` (RA8FW-1547).
//! Exports host-testable pure Zig modules (`console`, `wav`, `http`) plus the
//! ARM C ABI archive (`ra8_c6_camera_server`) backed by `inc/c6_camera_server.h`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const c_header_source =
    \\#include <stdbool.h>
    \\#include <stddef.h>
    \\#include <stdint.h>
    \\#include "tx_api.h"
    \\#include "nx_api.h"
    \\#include "nx_ether_driver_c6.h"
    \\#include "ra8_attributes.h"
    \\#include "ra8_audio.h"
    \\#include "ra8_audio_source_pdm.h"
    \\#include "ra8_board_ek_ra8d2.h"
    \\#include "ra8_c6link.h"
    \\#include "ra8_c6link_wifi.h"
    \\#include "ra8_err.h"
    \\#include "ra8_esp_hosted_c6link.h"
    \\#include "ra8_esp_hosted_port.h"
    \\#include "ra8_ipif.h"
    \\#include "ra8_ipif_wifi.h"
    \\#include "ra8_isr.h"
    \\#include "ra8_mstp.h"
    \\#include "ra8_net_provision.h"
    \\#include "ra8_register_guard.h"
    \\#include "ra8_sdramc.h"
    \\#include "ra8_time.h"
    \\#include "ra8_wifi.h"
    \\#include "c6_camera_server.h"
    \\
;

fn translateHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const header = wf.add("c6_cam_c.h", c_header_source);
    const libc_shim = b.addWriteFiles();
    _ = libc_shim.add("stdlib.h", "#pragma once\n#include <stddef.h>\nint abs(int);\n");
    _ = libc_shim.add("stdio.h", "#pragma once\n#include <stddef.h>\n");
    _ = libc_shim.add("string.h", "#pragma once\n#include <stddef.h>\nvoid *memcpy(void *, const void *, size_t);\nvoid *memset(void *, int, size_t);\nint memcmp(const void *, const void *, size_t);\nsize_t strlen(const char *);\n");
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = false,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("RA8_FREESTANDING", "1");
    translator.defineCMacro("TX_INCLUDE_USER_DEFINE_FILE", "1");

    const netxduo = b.dependency("netxduo", .{});

    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("../network_provision/inc"));
    translator.addIncludePath(b.path("../../../../arch/armv8m/inc"));
    translator.addIncludePath(b.path("../../../../arch"));
    translator.addIncludePath(b.path("../../../../libs/if/inc"));
    translator.addIncludePath(b.path("../../../../libs/ra8_core/inc"));
    translator.addIncludePath(b.path("../../../../libs/ra8_hal/inc"));
    translator.addIncludePath(b.path("../../../../libs/ra8_board_ek_ra8d2/inc"));
    translator.addIncludePath(b.path("../../../../libs/ra8_c6link/inc"));
    translator.addIncludePath(b.path("../../../../libs/ra8_wifi/inc"));
    translator.addIncludePath(b.path("../../../../libs/ra8_audio/inc"));
    translator.addIncludePath(b.path("../../../../soc/ra8/inc"));
    const rtos_wf = b.addWriteFiles();
    for ([_][]const u8{ "tx_api.h", "tx_port.h", "tx_thread.h", "tx_timer.h", "tx_trace.h", "tx_user.h" }) |h| {
        _ = rtos_wf.addCopyFile(b.path(b.fmt("../../../../libs/ra8_zig_rtos/inc/{s}.in", .{h})), h);
    }
    translator.addIncludePath(rtos_wf.getDirectory());
    translator.addIncludePath(b.path("../../../../port/netxduo/inc"));
    const c6proto = b.dependency("ra8_zig_c6proto", .{});
    translator.addIncludePath(c6proto.namedWriteFiles("c6proto_headers").getDirectory());
    translator.addIncludePath(c6proto.namedWriteFiles("c6proto_idf_headers").getDirectory());
    translator.addSystemIncludePath(netxduo.path("common/inc"));
    translator.addSystemIncludePath(netxduo.path("crypto_libraries/inc"));
    translator.addSystemIncludePath(netxduo.path("nx_secure/inc"));
    translator.addSystemIncludePath(netxduo.path("ports/cortex_m85/gnu/inc"));
    translator.addSystemIncludePath(netxduo.path("addons/dhcp"));
    translator.addSystemIncludePath(libc_shim.getDirectory());
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const np_dep = b.dependency("ra8_net_provision", .{
        .target = target,
        .optimize = optimize,
    });
    const np_mod = np_dep.module("network_provision");

    const console_mod = b.addModule("c6_cam_console", .{
        .root_source_file = b.path("src/console.zig"),
        .target = target,
        .optimize = optimize,
    });
    const wav_mod = b.addModule("c6_cam_wav", .{
        .root_source_file = b.path("src/wav.zig"),
        .target = target,
        .optimize = optimize,
    });
    const http_mod = b.addModule("c6_cam_http", .{
        .root_source_file = b.path("src/http.zig"),
        .target = target,
        .optimize = optimize,
    });
    http_mod.addImport("console", console_mod);

    if (target.result.os.tag == .freestanding) {
        const c_mod = translateHeaders(b, target, optimize);
        const core_dep = b.dependency("ra8_core", .{
            .target = target,
            .optimize = optimize,
        });
        const board_dep = b.dependency("ra8_board_ek_ra8d2", .{
            .target = target,
            .optimize = optimize,
        });
        const lib_mod = b.addModule("c6_camera_server", .{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
        lib_mod.addImport("c", c_mod);
        lib_mod.addImport("network_provision", np_mod);
        lib_mod.addImport("console", console_mod);
        lib_mod.addImport("wav", wav_mod);
        lib_mod.addImport("http", http_mod);
        lib_mod.addImport("ra8_core", core_dep.module("ra8_core"));
        lib_mod.addImport("ra8_board_ek_ra8d2", board_dep.module("ra8_board_ek_ra8d2"));

        const library = b.addLibrary(.{
            .name = "ra8_c6_camera_server",
            .linkage = .static,
            .root_module = lib_mod,
        });
        library.bundle_compiler_rt = false;
        library.root_module.pic = true;
        library.installHeadersDirectory(b.path("inc"), "", .{});
        b.installArtifact(library);
    }

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/camera_server_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("console", console_mod);
    test_mod.addImport("wav", wav_mod);
    test_mod.addImport("http", http_mod);
    const tests = b.addTest(.{ .root_module = test_mod });

    const test_step = b.step("test", "Run Zig c6_camera_server tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
