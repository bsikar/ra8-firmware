//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package providing:
//!   - First-party BLE host stack (`ra8_ble_host`)
//!   - Apache NimBLE C-ABI compatibility layer + static SRAM pool (`ra8_ble_host_compat`)
//!   - ESP32-C6 SPI HCI bridge (`ra8_nimble_c6link`)
//!   - Host off-target `ble_hci_ra8_ble` port archive (`ra8_nimble_host_port`)
//!   - Generated header directories (`ble_headers`, `ble_threadx_os_headers`) from `.h.in`

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const HeaderCopy = struct { src: []const u8, dst: []const u8 };

const ble_header_copies = [_]HeaderCopy{
    .{ .src = "inc/ble_hci_c6link.h.in", .dst = "ble_hci_c6link.h" },
    .{ .src = "inc/ble_hci_ra8_ble.h.in", .dst = "ble_hci_ra8_ble.h" },
    .{ .src = "inc/nimble_npl_threadx.h.in", .dst = "nimble_npl_threadx.h" },
    .{ .src = "inc/nimble_port_alloc.h.in", .dst = "nimble_port_alloc.h" },
    .{ .src = "inc/nimble/nimble_npl.h.in", .dst = "nimble/nimble_npl.h" },
    .{ .src = "inc/nimble/nimble_npl_os_log.h.in", .dst = "nimble/nimble_npl_os_log.h" },
    .{ .src = "inc/nimble/nimble_port.h.in", .dst = "nimble/nimble_port.h" },
    .{ .src = "inc/nimble/transport.h.in", .dst = "nimble/transport.h" },
    .{ .src = "inc/os/os_mbuf.h.in", .dst = "os/os_mbuf.h" },
    .{ .src = "inc/syscfg/syscfg.h.in", .dst = "syscfg/syscfg.h" },
    .{ .src = "inc/host/ble_hs.h.in", .dst = "host/ble_hs.h" },
    .{ .src = "inc/services/gap/ble_svc_gap.h.in", .dst = "services/gap/ble_svc_gap.h" },
    .{ .src = "inc/services/gatt/ble_svc_gatt.h.in", .dst = "services/gatt/ble_svc_gatt.h" },
    .{ .src = "inc/services/bas/ble_svc_bas.h.in", .dst = "services/bas/ble_svc_bas.h" },
    .{ .src = "inc/store/config/ble_store_config.h.in", .dst = "store/config/ble_store_config.h" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const ble_hdr_wf = b.addNamedWriteFiles("ble_headers");
    for (ble_header_copies) |h| {
        _ = ble_hdr_wf.addCopyFile(b.path(h.src), h.dst);
    }

    const tx_os_wf = b.addNamedWriteFiles("ble_threadx_os_headers");
    _ = tx_os_wf.addCopyFile(b.path("inc/nimble/nimble_npl_os.h.in"), "nimble/nimble_npl_os.h");

    const ble_module = b.addModule("ra8_ble_host", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = if (!is_freestanding) true else null,
    });
    const library = b.addLibrary(.{
        .name = "ra8_ble_host",
        .linkage = .static,
        .root_module = lib_module,
    });
    library.bundle_compiler_rt = !is_freestanding;
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = if (!is_freestanding) true else null,
        .unwind_tables = if (is_freestanding) .none else null,
    });
    compat_mod.addImport("ra8_ble_host", ble_module);
    const compat_lib = b.addLibrary(.{
        .name = "ra8_ble_host_compat",
        .linkage = .static,
        .root_module = compat_mod,
    });
    compat_lib.bundle_compiler_rt = !is_freestanding;
    compat_lib.link_function_sections = true;
    compat_lib.link_data_sections = true;
    b.installArtifact(compat_lib);

    const c6link_mod = b.createModule(.{
        .root_source_file = b.path("src/ble_hci_c6link.zig"),
        .target = target,
        .optimize = optimize,
        .pic = if (!is_freestanding) true else null,
        .unwind_tables = if (is_freestanding) .none else null,
    });
    const c6link_lib = b.addLibrary(.{
        .name = "ra8_nimble_c6link",
        .linkage = .static,
        .root_module = c6link_mod,
    });
    c6link_lib.bundle_compiler_rt = !is_freestanding;
    c6link_lib.link_function_sections = true;
    c6link_lib.link_data_sections = true;
    b.installArtifact(c6link_lib);

    if (!is_freestanding) {
        addHostPortArtifact(b, target, optimize, ble_hdr_wf.getDirectory());
    }

    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_ble_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_compat_mod.addImport("ra8_ble_host", cm85_ble_mod);
    const check_freestanding = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 compilation with zero OS/heap dependencies",
    );
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_ble_host_cm85_check", .root_module = cm85_ble_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_ble_host_compat_cm85_check", .root_module = cm85_compat_mod }).step);

    const test_step = b.step("test", "Run all ra8_ble_host unit, loopback, port, and fuzz tests");
    const suites = [_]struct { name: []const u8, root: []const u8 }{
        .{ .name = "hci", .root = "tests/hci_test.zig" },
        .{ .name = "l2cap", .root = "tests/l2cap_test.zig" },
        .{ .name = "att_gatt", .root = "tests/att_gatt_test.zig" },
        .{ .name = "gap", .root = "tests/gap_test.zig" },
        .{ .name = "smp", .root = "tests/smp_test.zig" },
        .{ .name = "loopback", .root = "tests/loopback_test.zig" },
        .{ .name = "fuzz", .root = "tests/fuzz_test.zig" },
    };
    for (suites) |suite| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("ra8_ble_host", ble_module);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = suite.name, .root_module = test_mod })).step);
    }

    const alloc_mod = b.createModule(.{
        .root_source_file = b.path("src/nimble_port_alloc.zig"),
        .target = target,
        .optimize = optimize,
    });
    const port_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/nimble_port_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    port_test_mod.addImport("nimble_port_alloc", alloc_mod);
    port_test_mod.addImport("ble_hci_c6link", c6link_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "nimble_port", .root_module = port_test_mod })).step);

    const compat_raw_mod = b.createModule(.{
        .root_source_file = b.path("src/nimble_compat.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_raw_mod.addImport("ra8_ble_host", ble_module);
    const compat_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/nimble_compat_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_test_mod.addImport("nimble_compat", compat_raw_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "nimble_compat", .root_module = compat_test_mod })).step);
}

fn addHostPortArtifact(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    ble_hdr_dir: std.Build.LazyPath,
) void {
    const translate_c = b.lazyImport(@This(), "translate_c") orelse return;
    const translate_c_dep = b.lazyDependency("translate_c", .{}) orelse return;
    const wf = b.addWriteFiles();
    const hdr = wf.add("ble_hci_ra8_ble_host_c.h",
        \\#include "ble_hci_ra8_ble.h"
        \\#include "syscfg/syscfg.h"
        \\#include "os/os_mbuf.h"
        \\#include "nimble/transport.h"
        \\#include "ra8_ble.h"
        \\#include "ra8_err.h"
        \\
    );
    const translator: translate_c.Translator = .init(translate_c_dep, .{
        .c_source_file = hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.addIncludePath(b.path("../../libs/fw_core/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_hal/inc"));
    translator.addSystemIncludePath(b.path("../../tests/wireless/inc/nimble_host"));
    translator.addSystemIncludePath(ble_hdr_dir);

    const mod = b.createModule(.{
        .root_source_file = b.path("src/ble_hci_ra8_ble.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    mod.addImport("c", translator.mod);
    const lib = b.addLibrary(.{
        .name = "ra8_nimble_host_port",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    b.installArtifact(lib);
}
