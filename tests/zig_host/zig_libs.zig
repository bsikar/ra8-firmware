// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig workspace module registry for the host unit test build.
//! Zero legacy C-ABI `.a` archives are built or linked by host test suites.

const std = @import("std");
const workspace = @import("../../build/workspace/all.zig");

pub const ZigArchives = struct {
    /// Empty slice retained for caller compatibility (zero `.a` archives).
    standard: []const *std.Build.Step.Compile = &.{},
    ra8_posix_mod: *std.Build.Module,
    ra8_posix_test_mod: *std.Build.Module,
    ra8_board_ra8p1_mod: *std.Build.Module,
    ra8_ble_host_dep: workspace.Package,
    fw_update_bundle: *std.Build.Module,
    fw_update_pipeline: *std.Build.Module,
    fw_core_mod: *std.Build.Module,
    ra8_freestanding_prefixed_mod: *std.Build.Module,
    ra8_board_ek_ra8d2_mod: *std.Build.Module,
    compress_mod: *std.Build.Module,
    deflate_mod: *std.Build.Module,
    imgdec_mod: *std.Build.Module,
    jpeg_mod: *std.Build.Module,
    unarch_mod: *std.Build.Module,
    mem_mod: *std.Build.Module,
    fs_mod: *std.Build.Module,
    fw_fs_mod: *std.Build.Module,
    fw_box_mod: *std.Build.Module,
    fw_ui_mod: *std.Build.Module,
    fw_keyboard_mod: *std.Build.Module,
    fw_ota_mod: *std.Build.Module,
    fw_app_mod: *std.Build.Module,
    fw_widget_mod: *std.Build.Module,
    fw_wdt_supervisor_mod: *std.Build.Module,
    fw_gfx_mod: *std.Build.Module,
    fw_mem_mod: *std.Build.Module,
    fw_imgdec_mod: *std.Build.Module,
    fw_webp_mod: *std.Build.Module,
    fw_jpeg_mod: *std.Build.Module,
    fw_deflate_mod: *std.Build.Module,
    widget_paint_abi_mod: *std.Build.Module,
    sdmmc_mod: *std.Build.Module,
    ra8_hal_mod: *std.Build.Module,
    ra8_regs_mod: *std.Build.Module,
    ra8_ext_ic_mod: *std.Build.Module,
    fw_xml_mod: *std.Build.Module,
    ra8_io_mod: *std.Build.Module,
    ra8_usb_pal_mod: *std.Build.Module,
    ra8_devcfg_mod: *std.Build.Module,
    ra8_rot_mod: *std.Build.Module,

    pub fn init(
        b: *std.Build,
        target: std.Build.ResolvedTarget,
        optimize: std.lang.Optimize,
        _: workspace.Package,
    ) ZigArchives {
        const dep_opts: workspace.Options = .{ .target = target, .optimize = optimize };
        const fw_core_dep = workspace.dependency(b, "fw_core", dep_opts);
        const ra8_hal_dep = workspace.dependency(b, "ra8_hal", dep_opts);
        const ra8_ext_ic_dep = workspace.dependency(b, "ra8_ext_ic", dep_opts);
        const ra8_posix_dep = workspace.dependency(b, "ra8_posix", dep_opts);
        const ra8_posix_test_dep = workspace.dependency(b, "ra8_posix", .{
            .target = target,
            .optimize = optimize,
            .posix_test = true,
        });
        const fw_update_dep = workspace.dependency(b, "fw_update", dep_opts);
        const fw_widget_dep = workspace.dependency(b, "fw_widget", dep_opts);
        const fw_fs_mod = workspace.dependency(b, "fw_fs", dep_opts).module("fw_fs");
        const fw_mem_mod = workspace.dependency(b, "fw_mem", dep_opts).module("fw_mem");
        const fw_imgdec_mod = workspace.dependency(b, "fw_imgdec", dep_opts).module("fw_imgdec");
        const fw_jpeg_mod = workspace.dependency(b, "fw_jpeg", dep_opts).module("fw_jpeg");
        const fw_deflate_mod = workspace.dependency(b, "fw_deflate", dep_opts).module("fw_deflate");

        return .{
            .ra8_posix_mod = ra8_posix_dep.module("ra8_posix"),
            .ra8_posix_test_mod = ra8_posix_test_dep.module("ra8_posix"),
            .ra8_board_ra8p1_mod = workspace.dependency(b, "ra8_board_ra8p1", dep_opts).module("ra8_board_ra8p1"),
            .ra8_ble_host_dep = workspace.dependency(b, "ra8_ble_host", dep_opts),
            .fw_update_bundle = fw_update_dep.module("bundle"),
            .fw_update_pipeline = fw_update_dep.module("pipeline"),
            .fw_core_mod = fw_core_dep.module("fw_core"),
            .ra8_freestanding_prefixed_mod = fw_core_dep.module("ra8_freestanding"),
            .ra8_board_ek_ra8d2_mod = workspace.dependency(b, "ra8_board_ek_ra8d2", dep_opts).module("ra8_board_ek_ra8d2"),
            .compress_mod = workspace.dependency(b, "fw_compress", dep_opts).module("fw_compress"),
            .deflate_mod = fw_deflate_mod,
            .imgdec_mod = fw_imgdec_mod,
            .jpeg_mod = fw_jpeg_mod,
            .unarch_mod = workspace.dependency(b, "fw_unarch", dep_opts).module("fw_unarch"),
            .mem_mod = fw_mem_mod,
            .fs_mod = fw_fs_mod,
            .fw_fs_mod = fw_fs_mod,
            .fw_box_mod = workspace.dependency(b, "fw_box", dep_opts).module("fw_box"),
            .fw_ui_mod = workspace.dependency(b, "fw_ui", dep_opts).module("fw_ui"),
            .fw_keyboard_mod = workspace.dependency(b, "fw_keyboard", dep_opts).module("fw_keyboard"),
            .fw_ota_mod = workspace.dependency(b, "fw_ota", dep_opts).module("fw_ota"),
            .fw_app_mod = workspace.dependency(b, "fw_app", dep_opts).module("fw_app"),
            .fw_widget_mod = fw_widget_dep.module("fw_widget"),
            .fw_wdt_supervisor_mod = workspace.dependency(b, "fw_wdt_supervisor", dep_opts).module("fw_wdt_supervisor"),
            .fw_gfx_mod = workspace.dependency(b, "fw_gfx", dep_opts).module("fw_gfx"),
            .fw_mem_mod = fw_mem_mod,
            .fw_imgdec_mod = fw_imgdec_mod,
            .fw_webp_mod = workspace.dependency(b, "fw_webp", dep_opts).module("fw_webp"),
            .fw_jpeg_mod = fw_jpeg_mod,
            .fw_deflate_mod = fw_deflate_mod,
            .widget_paint_abi_mod = fw_widget_dep.module("widget_paint_abi"),
            .sdmmc_mod = workspace.dependency(b, "ra8_sdmmc_spi", dep_opts).module("ra8_sdmmc_spi"),
            .ra8_hal_mod = ra8_hal_dep.module("ra8_hal"),
            .ra8_regs_mod = ra8_hal_dep.module("ra8_regs"),
            .ra8_ext_ic_mod = ra8_ext_ic_dep.module("ra8_ext_ic"),
            .fw_xml_mod = workspace.dependency(b, "fw_xml", dep_opts).module("fw_xml"),
            .ra8_io_mod = workspace.dependency(b, "ra8_io", dep_opts).module("ra8_io"),
            .ra8_usb_pal_mod = workspace.dependency(b, "ra8_usb_pal", dep_opts).module("ra8_usb_pal"),
            .ra8_devcfg_mod = workspace.dependency(b, "ra8_devcfg", dep_opts).module("ra8_devcfg"),
            .ra8_rot_mod = workspace.dependency(b, "ra8_rot", dep_opts).module("ra8_rot"),
        };
    }

    /// Wire native Zig firmware facade imports into host-compiled example modules.
    pub fn addHostFirmwareImports(self: ZigArchives, mod: *std.Build.Module) void {
        mod.addImport("fw_core", self.fw_core_mod);
        mod.addImport("ra8_board", self.ra8_board_ek_ra8d2_mod);
        mod.addImport("ra8_board_ek_ra8d2", self.ra8_board_ek_ra8d2_mod);
        mod.addImport("ra8_hal", self.ra8_hal_mod);
        mod.addImport("ra8_regs", self.ra8_regs_mod);
        mod.addImport("ra8_ext_ic", self.ra8_ext_ic_mod);
        mod.addImport("ra8_io", self.ra8_io_mod);
        mod.addImport("ra8_usb_pal", self.ra8_usb_pal_mod);
        mod.addImport("fw_box", self.fw_box_mod);
        mod.addImport("fw_ui", self.fw_ui_mod);
        mod.addImport("fw_keyboard", self.fw_keyboard_mod);
        mod.addImport("fw_ota", self.fw_ota_mod);
        mod.addImport("fw_app", self.fw_app_mod);
        mod.addImport("fw_widget", self.fw_widget_mod);
        mod.addImport("fw_wdt_supervisor", self.fw_wdt_supervisor_mod);
        mod.addImport("fw_gfx", self.fw_gfx_mod);
        mod.addImport("fw_mem", self.fw_mem_mod);
        mod.addImport("fw_fs", self.fw_fs_mod);
    }

    pub fn linkAll(_: ZigArchives, _: *std.Build.Module) void {}
    pub fn linkAllReflowV2(_: ZigArchives, _: *std.Build.Module) void {}
};
