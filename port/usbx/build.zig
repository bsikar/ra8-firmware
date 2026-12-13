//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `port/usbx` Zig middleware glue:
//! - CMake ARM object artifacts (`obj/ux_dcd_ra8_usb.o` and
//!   `obj/ux_device_class_storage_inquiry.o`) when `-Dusbx-root=...` and
//!   `-Dthreadx-root=...` are supplied
//! - Native unit tests (`zig build test`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const ArmUnit = struct {
    name: []const u8,
    source: []const u8,
    headers: []const u8,
};

const CrossOpts = struct {
    usbx_root: []const u8,
    threadx_root: []const u8,
    gcc_inc: ?[]const u8,
    libc_inc: ?[]const u8,
    ux_max_slave_lun: u32,
    ux_request_data_max_length: u32,
    polled_only: bool,
    threadx_non_secure: bool,
    periph_ns_alias: bool,
    trustzone_enable: bool,
};

fn addCrossObject(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    unit: ArmUnit,
    opts: CrossOpts,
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
    translator.defineCMacro("UX_SOURCE_CODE", "1");
    translator.defineCMacro("UX_DEVICE_SIDE_ONLY", "1");
    translator.defineCMacro("UX_MAX_SLAVE_LUN", b.fmt("{d}", .{opts.ux_max_slave_lun}));
    translator.defineCMacro("UX_SLAVE_REQUEST_DATA_MAX_LENGTH", b.fmt("{d}", .{opts.ux_request_data_max_length}));
    if (opts.polled_only) translator.defineCMacro("RA8_USB_POLLED_ONLY", "1");
    if (opts.threadx_non_secure) translator.defineCMacro("RA8_THREADX_NON_SECURE", "1");
    if (opts.periph_ns_alias) translator.defineCMacro("RA8_PERIPH_NS_ALIAS", "1");
    if (opts.trustzone_enable) translator.defineCMacro("RA8_TRUSTZONE_ENABLE", "1");

    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("../threadx/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_core/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_hal/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_usb_pal/inc"));
    translator.addIncludePath(b.path("../../soc/ra8/inc"));
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ opts.usbx_root, "common/core/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ opts.usbx_root, "common/usbx_device_classes/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ opts.usbx_root, "ports/cortex_m33/gnu/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ opts.threadx_root, "common/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ opts.threadx_root, "ports/cortex_m85/gnu/inc" }) });
    if (opts.gcc_inc) |dir| translator.addSystemIncludePath(.{ .cwd_relative = dir });
    if (opts.libc_inc) |dir| translator.addSystemIncludePath(.{ .cwd_relative = dir });

    const mod = b.createModule(.{
        .root_source_file = b.path(unit.source),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    mod.addImport("c", translator.mod);
    const obj = b.addObject(.{ .name = unit.name, .root_module = mod });
    obj.bundle_compiler_rt = false;
    obj.link_function_sections = true;
    obj.link_data_sections = true;
    b.getInstallStep().dependOn(&b.addInstallFile(obj.getEmittedBin(), b.fmt("obj/{s}.o", .{unit.name})).step);
}

fn addHostTranslator(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) *std.Build.Module {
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
    translator.defineCMacro("UX_SOURCE_CODE", "1");
    translator.defineCMacro("UX_MAX_SLAVE_LUN", "2");
    translator.defineCMacro("UX_SLAVE_REQUEST_DATA_MAX_LENGTH", "4096");
    translator.addIncludePath(b.path("tests/host_stubs"));
    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("../../libs/ra8_core/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_hal/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_usb_pal/inc"));
    translator.addIncludePath(b.path("../../soc/ra8/inc"));
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const usbx_root = b.option([]const u8, "usbx-root", "Path to vendored USBX package");
    const threadx_root = b.option([]const u8, "threadx-root", "Path to vendored ThreadX package");
    const gcc_inc = b.option([]const u8, "gcc-inc", "GCC compiler fixed include directory");
    const libc_inc = b.option([]const u8, "libc-inc", "Cross sysroot libc include directory");
    const ux_max_slave_lun = b.option(u32, "ux-max-slave-lun", "UX_MAX_SLAVE_LUN value") orelse 2;
    const ux_request_data_max_length = b.option(u32, "ux-request-data-max-length", "UX_SLAVE_REQUEST_DATA_MAX_LENGTH value") orelse 4096;
    const polled_only = b.option(bool, "polled-only", "Define RA8_USB_POLLED_ONLY") orelse false;
    const threadx_non_secure = b.option(bool, "threadx-non-secure", "Define RA8_THREADX_NON_SECURE") orelse false;
    const periph_ns_alias = b.option(bool, "periph-ns-alias", "Define RA8_PERIPH_NS_ALIAS") orelse false;
    const trustzone_enable = b.option(bool, "trustzone-enable", "Define RA8_TRUSTZONE_ENABLE") orelse false;
    const dcd_only = b.option(bool, "dcd-only", "Build only the ux_dcd_ra8_usb object") orelse false;

    if (usbx_root != null and threadx_root != null) {
        const opts = CrossOpts{
            .usbx_root = usbx_root.?,
            .threadx_root = threadx_root.?,
            .gcc_inc = gcc_inc,
            .libc_inc = libc_inc,
            .ux_max_slave_lun = ux_max_slave_lun,
            .ux_request_data_max_length = ux_request_data_max_length,
            .polled_only = polled_only,
            .threadx_non_secure = threadx_non_secure,
            .periph_ns_alias = periph_ns_alias,
            .trustzone_enable = trustzone_enable,
        };
        const dcd_unit = ArmUnit{
            .name = "ux_dcd_ra8_usb",
            .source = "src/ux_dcd_ra8_usb.zig",
            .headers =
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "ra8_check.h"
            \\#include "ra8_elc_regs.h"
            \\#include "ra8_isr.h"
            \\#include "ra8_log.h"
            \\#include "ra8_usb_regs.h"
            \\#include "tx_api.h"
            \\#include "ux_api.h"
            \\#include "ux_dcd_ra8_usb.h"
            \\#include "ux_dcd_ra8_usb_internal.h"
            \\#include "ux_device_port.h"
            \\#include "ux_device_stack.h"
            \\#include "ux_system.h"
            \\#include "ux_utility.h"
            \\
            ,
        };
        addCrossObject(b, target, optimize, dcd_unit, opts);

        if (!dcd_only) {
            const inq_unit = ArmUnit{
                .name = "ux_device_class_storage_inquiry",
                .source = "src/ux_device_class_storage_inquiry.zig",
                .headers =
                \\#include <stdint.h>
                \\#include "ra8_attributes.h"
                \\#include "ux_api.h"
                \\#include "ux_device_class_storage.h"
                \\#include "ux_device_stack.h"
                \\#include "ux_utility.h"
                \\
                ,
            };
            addCrossObject(b, target, optimize, inq_unit, opts);
        }
    }

    const test_step = b.step("test", "Run port/usbx host unit tests");
    const host_c = addHostTranslator(b, target, optimize);
    const dcd_mod = b.createModule(.{
        .root_source_file = b.path("src/ux_dcd_ra8_usb.zig"),
        .target = target,
        .optimize = optimize,
    });
    dcd_mod.addImport("c", host_c);
    const inq_mod = b.createModule(.{
        .root_source_file = b.path("src/ux_device_class_storage_inquiry.zig"),
        .target = target,
        .optimize = optimize,
    });
    inq_mod.addImport("c", host_c);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/usbx_port_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("c", host_c);
    test_mod.addImport("ux_dcd", dcd_mod);
    test_mod.addImport("ux_inquiry", inq_mod);
    const test_exe = b.addTest(.{ .root_module = test_mod });
    test_step.dependOn(&b.addRunArtifact(test_exe).step);
}
