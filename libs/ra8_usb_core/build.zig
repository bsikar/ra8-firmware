//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 USB 2.0 Device & Host stack (`ra8_usb_core`).
//! Exports first-party stack, USBX C-ABI compatibility archive (`ra8_usb_core_compat`),
//! and generated C headers (`usb_headers`, `usb_host_stubs`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const HeaderCopy = struct { src: []const u8, dst: []const u8 };

const usb_header_copies = [_]HeaderCopy{
    .{ .src = "inc/ux_api.h.in", .dst = "ux_api.h" },
    .{ .src = "inc/ux_system.h.in", .dst = "ux_system.h" },
    .{ .src = "inc/ux_utility.h.in", .dst = "ux_utility.h" },
    .{ .src = "inc/ux_device_stack.h.in", .dst = "ux_device_stack.h" },
    .{ .src = "inc/ux_device_class_cdc_acm.h.in", .dst = "ux_device_class_cdc_acm.h" },
    .{ .src = "inc/ux_device_class_hid.h.in", .dst = "ux_device_class_hid.h" },
    .{ .src = "inc/ux_device_class_storage.h.in", .dst = "ux_device_class_storage.h" },
    .{ .src = "inc/ux_device_class_dfu.h.in", .dst = "ux_device_class_dfu.h" },
    .{ .src = "inc/ux_dcd_ra8_usb.h.in", .dst = "ux_dcd_ra8_usb.h" },
    .{ .src = "inc/ux_dcd_ra8_usb_internal.h.in", .dst = "ux_dcd_ra8_usb_internal.h" },
    .{ .src = "inc/ux_device_port.h.in", .dst = "ux_device_port.h" },
};

const host_stub_copies = [_]HeaderCopy{
    .{ .src = "inc/host_stubs/tx_api.h.in", .dst = "tx_api.h" },
    .{ .src = "inc/host_stubs/ux_api.h.in", .dst = "ux_api.h" },
    .{ .src = "inc/host_stubs/ux_device_class_storage.h.in", .dst = "ux_device_class_storage.h" },
    .{ .src = "inc/host_stubs/ux_device_stack.h.in", .dst = "ux_device_stack.h" },
    .{ .src = "inc/host_stubs/ux_system.h.in", .dst = "ux_system.h" },
    .{ .src = "inc/host_stubs/ux_utility.h.in", .dst = "ux_utility.h" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const usb_hdr_wf = b.addNamedWriteFiles("usb_headers");
    for (usb_header_copies) |h| _ = usb_hdr_wf.addCopyFile(b.path(h.src), h.dst);
    const stub_wf = b.addNamedWriteFiles("usb_host_stubs");
    for (host_stub_copies) |h| _ = stub_wf.addCopyFile(b.path(h.src), h.dst);
    const drv_hdr_wf = b.addNamedWriteFiles("usb_driver_headers");
    for (usb_header_copies[8..]) |h| _ = drv_hdr_wf.addCopyFile(b.path(h.src), h.dst);

    const usb_mod = b.addModule("ra8_usb_core", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib = b.addLibrary(.{
        .name = "ra8_usb_core",
        .linkage = .static,
        .root_module = usb_mod,
    });
    lib.bundle_compiler_rt = !is_freestanding;
    if (!is_freestanding) lib.root_module.pic = true;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    b.installArtifact(lib);

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = if (!is_freestanding) true else null,
        .unwind_tables = if (is_freestanding) .none else null,
    });
    compat_mod.addImport("ra8_usb_core", usb_mod);
    const compat_lib = b.addLibrary(.{
        .name = "ra8_usb_core_compat",
        .linkage = .static,
        .root_module = compat_mod,
    });
    compat_lib.bundle_compiler_rt = !is_freestanding;
    compat_lib.link_function_sections = true;
    compat_lib.link_data_sections = true;
    b.installArtifact(compat_lib);

    // Freestanding Cortex-M85 compile check to prove zero OS/heap dependencies.
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_compat_mod.addImport("ra8_usb_core", cm85_mod);
    const check_freestanding = b.step("check-freestanding", "Verify thumb-freestanding Cortex-M85 build");
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_core_cm85", .root_module = cm85_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_core_compat_cm85", .root_module = cm85_compat_mod }).step);

    const test_step = b.step("test", "Run all ra8_usb_core unit, compat, and wire-loopback tests");
    const test_files = [_][]const u8{
        "tests/ch9_desc_test.zig",
        "tests/device_cdc_test.zig",
        "tests/device_msc_test.zig",
        "tests/device_hid_test.zig",
        "tests/device_dfu_test.zig",
        "tests/device_uac_test.zig",
        "tests/host_hub_test.zig",
        "tests/host_cdc_ecm_test.zig",
        "tests/ra8_hal_adapter_test.zig",
        "tests/composite_and_edge_test.zig",
    };
    for (test_files) |tf| {
        const mod = b.createModule(.{
            .root_source_file = b.path(tf),
            .target = target,
            .optimize = optimize,
        });
        mod.addImport("ra8_usb_core", usb_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    const compat_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/ux_compat_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_test_mod.addImport("ra8_usb_core_compat", compat_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = compat_test_mod })).step);

    if (!is_freestanding) {
        addPortHostTest(b, target, optimize, drv_hdr_wf.getDirectory(), stub_wf.getDirectory(), test_step);
    }
}

fn addPortHostTest(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    hdr_dir: std.Build.LazyPath,
    stub_dir: std.Build.LazyPath,
    test_step: *std.Build.Step,
) void {
    const translate_c = b.lazyImport(@This(), "translate_c") orelse return;
    const tc_dep = b.lazyDependency("translate_c", .{}) orelse return;
    const header = b.addWriteFiles().add("usbx_host_c.h",
        \\#define UX_SOURCE_CODE
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "tx_api.h"
        \\#include "ux_api.h"
        \\#include "ux_device_stack.h"
        \\#include "ux_system.h"
        \\#include "ux_utility.h"
        \\#include "ux_device_class_storage.h"
        \\#include "ra8_check.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_log.h"
        \\#include "ra8_usb_regs.h"
        \\#include "ux_dcd_ra8_usb.h"
        \\#include "ux_dcd_ra8_usb_internal.h"
        \\#include "ux_device_port.h"
        \\
    );
    const translator: translate_c.Translator = .init(tc_dep, .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    translator.defineCMacro("UX_SOURCE_CODE", "1");
    translator.defineCMacro("UX_MAX_SLAVE_LUN", "2");
    translator.defineCMacro("UX_SLAVE_REQUEST_DATA_MAX_LENGTH", "4096");
    translator.addIncludePath(stub_dir);
    translator.addIncludePath(hdr_dir);
    translator.addIncludePath(b.path("../fw_core/inc"));
    translator.addIncludePath(b.path("../ra8_hal/inc"));
    translator.addIncludePath(b.path("../ra8_usb_pal/inc"));
    translator.addIncludePath(b.path("../../soc/ra8/inc"));

    const dcd_mod = b.createModule(.{
        .root_source_file = b.path("src/ux_dcd_ra8_usb.zig"),
        .target = target,
        .optimize = optimize,
    });
    dcd_mod.addImport("c", translator.mod);
    const inq_mod = b.createModule(.{
        .root_source_file = b.path("src/ux_device_class_storage_inquiry.zig"),
        .target = target,
        .optimize = optimize,
    });
    inq_mod.addImport("c", translator.mod);
    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/usbx_port_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("c", translator.mod);
    test_mod.addImport("ux_dcd", dcd_mod);
    test_mod.addImport("ux_inquiry", inq_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
}
