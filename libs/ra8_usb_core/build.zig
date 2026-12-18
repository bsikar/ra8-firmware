//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 USB 2.0 Device & Host stack (`ra8_usb_core`).
//! Exports first-party stack, USBX C-ABI compatibility archive (`ra8_usb_core_compat`),
//! and generated C headers (`usb_headers`).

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

fn addFreestandingChecks(b: *std.Build, dcd_opts_mod: *std.Build.Module) void {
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
    const cm85_ux_types_mod = b.createModule(.{
        .root_source_file = b.path("src/ux_compat_types.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_compat_mod.addImport("ra8_usb_core", cm85_mod);
    cm85_compat_mod.addImport("ux_compat_types", cm85_ux_types_mod);
    const cm85_fw_core = b.dependency("fw_core", .{ .target = cm85_target, .optimize = .ReleaseSmall }).module("fw_core");
    const cm85_ra8_hal = b.dependency("ra8_hal", .{ .target = cm85_target, .optimize = .ReleaseSmall }).module("ra8_hal");
    const cm85_soc_ra8 = b.dependency("soc_ra8", .{ .target = cm85_target, .optimize = .ReleaseSmall }).module("soc_ra8");
    const cm85_usb_pal = b.dependency("ra8_usb_pal", .{ .target = cm85_target, .optimize = .ReleaseSmall }).module("ra8_usb_pal");
    const cm85_dcd_mod = b.createModule(.{
        .root_source_file = b.path("src/ux_dcd_ra8_usb.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_dcd_mod.addImport("fw_core", cm85_fw_core);
    cm85_dcd_mod.addImport("ra8_hal", cm85_ra8_hal);
    cm85_dcd_mod.addImport("soc_ra8", cm85_soc_ra8);
    cm85_dcd_mod.addImport("ra8_usb_pal", cm85_usb_pal);
    cm85_dcd_mod.addImport("ux_compat_types", cm85_ux_types_mod);
    cm85_dcd_mod.addImport("usb_dcd_options", dcd_opts_mod);
    const cm85_inq_mod = b.createModule(.{
        .root_source_file = b.path("src/ux_device_class_storage_inquiry.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_inq_mod.addImport("ux_compat_types", cm85_ux_types_mod);

    const check_freestanding = b.step("check-freestanding", "Verify thumb-freestanding Cortex-M85 build");
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_core_cm85", .root_module = cm85_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_core_compat_cm85", .root_module = cm85_compat_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_dcd_cm85", .root_module = cm85_dcd_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_usb_inq_cm85", .root_module = cm85_inq_mod }).step);
}

fn addTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    is_freestanding: bool,
    usb_mod: *std.Build.Module,
    compat_mod: *std.Build.Module,
    ux_compat_types_mod: *std.Build.Module,
    fw_core_mod: *std.Build.Module,
    ra8_hal_mod: *std.Build.Module,
    soc_ra8_mod: *std.Build.Module,
    ra8_usb_pal_mod: *std.Build.Module,
    dcd_opts_mod: *std.Build.Module,
) void {
    const test_step = b.step("test", "Run all ra8_usb_core unit, compat, and wire-loopback tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = usb_mod })).step);

    const test_files = [_][]const u8{
        "tests/ch9_desc_test.zig",
        "tests/device_cdc_test.zig",
        "tests/device_msc_test.zig",
        "tests/device_hid_test.zig",
        "tests/device_dfu_test.zig",
        "tests/device_uac_test.zig",
        "tests/host_hub_test.zig",
        "tests/host_cdc_ecm_test.zig",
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
        const dcd_mod = b.createModule(.{
            .root_source_file = b.path("src/ux_dcd_ra8_usb.zig"),
            .target = target,
            .optimize = optimize,
        });
        dcd_mod.addImport("fw_core", fw_core_mod);
        dcd_mod.addImport("ra8_hal", ra8_hal_mod);
        dcd_mod.addImport("soc_ra8", soc_ra8_mod);
        dcd_mod.addImport("ra8_usb_pal", ra8_usb_pal_mod);
        dcd_mod.addImport("ux_compat_types", ux_compat_types_mod);
        dcd_mod.addImport("usb_dcd_options", dcd_opts_mod);

        const inq_mod = b.createModule(.{
            .root_source_file = b.path("src/ux_device_class_storage_inquiry.zig"),
            .target = target,
            .optimize = optimize,
        });
        inq_mod.addImport("ux_compat_types", ux_compat_types_mod);

        const port_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/usbx_port_test.zig"),
            .target = target,
            .optimize = optimize,
        });
        port_test_mod.addImport("ux_dcd", dcd_mod);
        port_test_mod.addImport("ux_inquiry", inq_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = port_test_mod })).step);
    }
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const usb_hdr_wf = b.addNamedWriteFiles("usb_headers");
    for (usb_header_copies) |h| _ = usb_hdr_wf.addCopyFile(b.path(h.src), h.dst);

    const ux_compat_types_mod = b.addModule("ux_compat_types", .{
        .root_source_file = b.path("src/ux_compat_types.zig"),
        .target = target,
        .optimize = optimize,
    });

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
    compat_mod.addImport("ux_compat_types", ux_compat_types_mod);
    const compat_lib = b.addLibrary(.{
        .name = "ra8_usb_core_compat",
        .linkage = .static,
        .root_module = compat_mod,
    });
    compat_lib.bundle_compiler_rt = !is_freestanding;
    compat_lib.link_function_sections = true;
    compat_lib.link_data_sections = true;
    b.installArtifact(compat_lib);

    const fw_core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const ra8_hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const soc_ra8_mod = b.dependency("soc_ra8", .{ .target = target, .optimize = optimize }).module("soc_ra8");
    const ra8_usb_pal_mod = b.dependency("ra8_usb_pal", .{ .target = target, .optimize = optimize }).module("ra8_usb_pal");

    const dcd_opts = b.addOptions();
    dcd_opts.addOption(bool, "polled_only", false);
    dcd_opts.addOption(bool, "ns_alias", false);
    dcd_opts.addOption(bool, "log_info", false);
    const dcd_opts_mod = dcd_opts.createModule();

    addFreestandingChecks(b, dcd_opts_mod);
    addTests(b, target, optimize, is_freestanding, usb_mod, compat_mod, ux_compat_types_mod, fw_core_mod, ra8_hal_mod, soc_ra8_mod, ra8_usb_pal_mod, dcd_opts_mod);
}
