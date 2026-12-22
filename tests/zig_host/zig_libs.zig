// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Migrated first-party Zig library archives for the host C unit test build.
//!
//! Instantiates every Zig library dependency once via `workspace.dependency(b, ...)` and
//! builds the vendored protobuf-c / esp-hosted RPC codec soup required by
//! `fw_c6link`. Mirrors `tests/cmake/zig_libraries.cmake` and
//! `tests/cmake/zig_link_order.cmake`.

const std = @import("std");
const workspace = @import("../zig_build_graph/workspace/all.zig");

const ArchiveSpec = struct {
    dep: []const u8,
    artifact: []const u8,
};

/// Standard host Zig archives linked by all `ra8_core_hal`-based host tests.
/// Multi-artifact packages (`epub`, `unarch`, `compress`) are fetched once and
/// contribute all of their installed archives.
const standard_archive_specs = [_]ArchiveSpec{
    .{ .dep = "fw_power_profile", .artifact = "fw_power_profile" },
    .{ .dep = "fw_epd_cal", .artifact = "fw_epd_cal" },
    .{ .dep = "fw_touch_cal", .artifact = "fw_touch_cal" },
    .{ .dep = "ra8_devcfg", .artifact = "ra8_devcfg" },
    .{ .dep = "fw_batt", .artifact = "fw_batt" },
    .{ .dep = "fw_translate", .artifact = "fw_translate" },
    .{ .dep = "fw_ui", .artifact = "fw_ui" },
    .{ .dep = "fw_app", .artifact = "fw_app" },
    .{ .dep = "fw_wdt_supervisor", .artifact = "fw_wdt_supervisor" },
    .{ .dep = "ra8_mpu", .artifact = "ra8_mpu" },
    .{ .dep = "fw_c6link", .artifact = "fw_c6link" },
    .{ .dep = "ra8_ble_host", .artifact = "ra8_nimble_c6link" },
    .{ .dep = "ra8_c6proto", .artifact = "ra8_esp_hosted_host" },
    .{ .dep = "ra8_net_pal", .artifact = "ra8_net_pal" },
    .{ .dep = "ra8_nsc", .artifact = "ra8_nsc" },
    .{ .dep = "ra8_net_provision", .artifact = "ra8_net_provision" },
    .{ .dep = "fw_lsm6dso", .artifact = "fw_lsm6dso" },
    .{ .dep = "ra8_board_ek_ra8d2", .artifact = "ra8_board_ek_ra8d2" },
    .{ .dep = "ereader", .artifact = "ereader" },
    .{ .dep = "ra8_hal", .artifact = "ra8_hal" },
    .{ .dep = "fw_rabook_compile", .artifact = "fw_rabook_compile" },
    .{ .dep = "ra8_io", .artifact = "vfs_compress" },
    .{ .dep = "fw_compress", .artifact = "fw_compress" },
    .{ .dep = "fw_deflate", .artifact = "fw_deflate_archive_api" },
    .{ .dep = "ra8_io", .artifact = "ra8_io" },
    .{ .dep = "fw_rabook_import", .artifact = "fw_rabook_import" },
    .{ .dep = "fw_fs", .artifact = "fw_fs" },
    .{ .dep = "fw_comic", .artifact = "fw_comic" },
    .{ .dep = "fw_epub", .artifact = "fw_epub" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_fs" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_open" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_chapter" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_toc" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_entry" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_xml" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_miniz" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_img_import" },
    .{ .dep = "fw_epub", .artifact = "fw_epub_img_tiles" },
    .{ .dep = "ra8_usb_pal", .artifact = "ra8_usb_pal" },
    .{ .dep = "fw_keyboard", .artifact = "fw_keyboard" },
    .{ .dep = "fw_audio", .artifact = "fw_audio" },
    .{ .dep = "fw_wifi", .artifact = "fw_wifi" },
    .{ .dep = "fw_ov5640", .artifact = "fw_ov5640" },
    .{ .dep = "if_ra8_vfs", .artifact = "if_ra8_vfs" },
    .{ .dep = "fw_camera", .artifact = "fw_camera" },
    .{ .dep = "if", .artifact = "if" },
    .{ .dep = "if_ra8_cgc", .artifact = "if_ra8_cgc" },
    .{ .dep = "if_ra8_gpt", .artifact = "if_ra8_gpt" },
    .{ .dep = "fw_ftl", .artifact = "fw_ftl" },
    .{ .dep = "ra8_sdmmc_spi", .artifact = "ra8_sdmmc_spi" },
    .{ .dep = "ra8_display_pal", .artifact = "ra8_display_pal" },
    .{ .dep = "fw_ota", .artifact = "fw_ota" },
    .{ .dep = "ra8_tz_secure_boot", .artifact = "ra8_tz_secure_boot" },
    .{ .dep = "ra8_rot", .artifact = "ra8_rot" },
    .{ .dep = "ra8_dfu", .artifact = "ra8_dfu_boot" },
    .{ .dep = "fw_camera_io", .artifact = "fw_camera_io" },
    .{ .dep = "fw_xml", .artifact = "fw_xml" },
    .{ .dep = "fw_net_policy", .artifact = "fw_net_policy" },
    .{ .dep = "fw_reflow", .artifact = "fw_reflow_parse" },
    .{ .dep = "fw_webp", .artifact = "fw_webp" },
    .{ .dep = "fw_imgdec", .artifact = "fw_imgdec" },
    .{ .dep = "fw_ttf", .artifact = "fw_ttf_arena_api" },
    .{ .dep = "fw_crypto", .artifact = "fw_crypto" },
    .{ .dep = "fw_tls", .artifact = "fw_tls" },
    .{ .dep = "fw_secure_app", .artifact = "fw_secure_app" },
    .{ .dep = "fw_mem", .artifact = "fw_mem" },
    .{ .dep = "fw_widget", .artifact = "fw_widget" },
    .{ .dep = "fw_box", .artifact = "fw_box" },
    .{ .dep = "fw_gfx", .artifact = "fw_gfx" },
    .{ .dep = "fw_jpeg", .artifact = "fw_jpeg" },
    .{ .dep = "fw_core", .artifact = "fw_core_zig" },
    .{ .dep = "fw_arch_armv8m", .artifact = "fw_arch_armv8m" },
    .{ .dep = "fw_jof", .artifact = "fw_jof" },
    .{ .dep = "fw_longstrip", .artifact = "fw_longstrip" },
    .{ .dep = "fw_zoom", .artifact = "fw_zoom" },
    .{ .dep = "fw_book", .artifact = "fw_book" },
    .{ .dep = "fw_unarch", .artifact = "unarch_io" },
    .{ .dep = "fw_unarch", .artifact = "unarch_tar" },
    .{ .dep = "fw_unarch", .artifact = "unarch_gzip" },
    .{ .dep = "fw_unarch", .artifact = "unarch_xz" },
    .{ .dep = "fw_unarch", .artifact = "unarch_xz_pool" },
};

pub const ZigArchives = struct {
    /// All standard host Zig static libraries (including `fw_modem_at_test_helpers`
    standard: []const *std.Build.Step.Compile,
    /// `fw_core` freestanding primitives built with `-Dabi-prefix=ra8_`.
    core_freestanding_prefixed: *std.Build.Step.Compile,
    /// `ra8_board_ra8p1` built with `-Dabi-prefix=ra8p1_test_`.
    board_ra8p1_prefixed: *std.Build.Step.Compile,
    /// `fw_cache_store` (depends on LevelX symbols, linked only by LevelX suites).
    cache_store: *std.Build.Step.Compile,
    /// Individual named archives needed by standalone/minimal targets.
    fw_fs: *std.Build.Step.Compile,
    fw_core_zig: *std.Build.Step.Compile,
    fw_arch_armv8m: *std.Build.Step.Compile,
    ra8_io: *std.Build.Step.Compile,
    fw_mem: *std.Build.Step.Compile,
    fw_if_fs: *std.Build.Step.Compile,
    ra8_posix: *std.Build.Step.Compile,
    ra8_posix_mod: *std.Build.Module,
    ra8_posix_test: *std.Build.Step.Compile,
    fw_wifi: *std.Build.Step.Compile,
    ra8_nimble_c6link: *std.Build.Step.Compile,
    ra8_ble_host_dep: workspace.Package,
    fw_app: *std.Build.Step.Compile,
    ra8_devcfg: *std.Build.Step.Compile,
    ra8_rot: *std.Build.Step.Compile,
    ra8_dfu_boot: *std.Build.Step.Compile,
    fw_update_bundle: *std.Build.Module,
    fw_update_pipeline: *std.Build.Module,
    fw_reflow_v2: *std.Build.Step.Compile,
    fw_core_mod: *std.Build.Module,
    ra8_freestanding_prefixed_mod: *std.Build.Module,
    ra8_board_ek_ra8d2_mod: *std.Build.Module,
    epub_mod: *std.Build.Module,
    jof_mod: *std.Build.Module,
    compress_mod: *std.Build.Module,
    deflate_mod: *std.Build.Module,
    imgdec_mod: *std.Build.Module,
    jpeg_mod: *std.Build.Module,
    unarch_mod: *std.Build.Module,
    mem_mod: *std.Build.Module,
    fs_mod: *std.Build.Module,
    fw_fs_mod: *std.Build.Module,
    fw_gfx_mod: *std.Build.Module,
    fw_mem_mod: *std.Build.Module,
    fw_imgdec_mod: *std.Build.Module,
    fw_jpeg_mod: *std.Build.Module,
    fw_deflate_mod: *std.Build.Module,
    fw_jof_mod: *std.Build.Module,
    widget_paint_abi_mod: *std.Build.Module,
    sdmmc_mod: *std.Build.Module,
    book_mod: *std.Build.Module,
    zoom_mod: *std.Build.Module,
    comic_mod: *std.Build.Module,
    rabook_compile_mod: *std.Build.Module,
    rabook_parity_fixtures_mod: *std.Build.Module,
    rabook_import_mod: *std.Build.Module,
    reflow_mod: *std.Build.Module,
    reflow_v2_mod: *std.Build.Module,
    ra8_hal_mod: *std.Build.Module,
    ra8_regs_mod: *std.Build.Module,
    fw_xml_mod: *std.Build.Module,
    ra8_io_mod: *std.Build.Module,
    ra8_usb_pal_mod: *std.Build.Module,
    fw_translate_mod: *std.Build.Module,

    /// Build the full set of migrated Zig archives and the `fw_c6link` protobuf soup.
    pub fn init(
        b: *std.Build,
        target: std.Build.ResolvedTarget,
        optimize: std.lang.Optimize,
        c6proto: workspace.Package,
    ) ZigArchives {
        var deps = std.StringHashMap(workspace.Package).init(b.allocator);
        var list: std.ArrayList(*std.Build.Step.Compile) = .empty;

        // Test-helper variant of fw_modem_at (carries both public ABI and priv_modem_* helpers).
        const modem_dep = workspace.dependency(b, "fw_modem_at", .{
            .target = target,
            .optimize = optimize,
            .test_helpers = true,
        });
        list.append(b.allocator, modem_dep.artifact("fw_modem_at_test_helpers")) catch @panic("OOM");

        for (standard_archive_specs) |spec| {
            const gop = deps.getOrPut(spec.dep) catch @panic("OOM");
            if (!gop.found_existing) {
                gop.value_ptr.* = workspace.dependency(b, spec.dep, .{
                    .target = target,
                    .optimize = optimize,
                });
            }
            list.append(b.allocator, gop.value_ptr.*.artifact(spec.artifact)) catch @panic("OOM");
        }

        // Pure-Zig ESP-Hosted framing and RPC protobuf codec.
        list.append(b.allocator, c6proto.artifact("ra8_c6proto")) catch @panic("OOM");

        const core_prefixed_dep = workspace.dependency(b, "fw_core", .{
            .target = target,
            .optimize = optimize,
            .abi_prefix = "ra8_",
        });
        const ra8p1_prefixed_dep = workspace.dependency(b, "ra8_board_ra8p1", .{
            .target = target,
            .optimize = optimize,
            .abi_prefix = "ra8p1_test_",
        });
        const cache_store_dep = workspace.dependency(b, "fw_cache_store", .{
            .target = target,
            .optimize = optimize,
        });
        const ra8_posix_dep = workspace.dependency(b, "ra8_posix", .{
            .target = target,
            .optimize = optimize,
        });
        const fw_update_dep = workspace.dependency(b, "fw_update", .{
            .target = target,
            .optimize = optimize,
        });
        const ra8_posix_test_dep = workspace.dependency(b, "ra8_posix", .{
            .target = target,
            .optimize = optimize,
            .posix_test = true,
        });

        return .{
            .standard = list.toOwnedSlice(b.allocator) catch @panic("OOM"),
            .core_freestanding_prefixed = core_prefixed_dep.artifact("fw_core"),
            .board_ra8p1_prefixed = ra8p1_prefixed_dep.artifact("ra8_board_ra8p1"),
            .cache_store = cache_store_dep.artifact("fw_cache_store"),
            .fw_fs = deps.get("fw_fs").?.artifact("fw_fs"),
            .fw_core_zig = deps.get("fw_core").?.artifact("fw_core_zig"),
            .fw_arch_armv8m = deps.get("fw_arch_armv8m").?.artifact("fw_arch_armv8m"),
            .ra8_io = deps.get("ra8_io").?.artifact("ra8_io"),
            .fw_mem = deps.get("fw_mem").?.artifact("fw_mem"),
            .fw_if_fs = deps.get("if").?.artifact("if"),
            .ra8_posix = ra8_posix_dep.artifact("ra8_posix"),
            .ra8_posix_mod = ra8_posix_dep.module("ra8_posix"),
            .ra8_posix_test = ra8_posix_test_dep.artifact("ra8_posix"),
            .fw_wifi = deps.get("fw_wifi").?.artifact("fw_wifi"),
            .ra8_nimble_c6link = deps.get("ra8_ble_host").?.artifact("ra8_nimble_c6link"),
            .ra8_ble_host_dep = deps.get("ra8_ble_host").?,
            .fw_app = deps.get("fw_app").?.artifact("fw_app"),
            .ra8_devcfg = deps.get("ra8_devcfg").?.artifact("ra8_devcfg"),
            .ra8_rot = deps.get("ra8_rot").?.artifact("ra8_rot"),
            .ra8_dfu_boot = deps.get("ra8_dfu").?.artifact("ra8_dfu_boot"),
            .fw_update_bundle = fw_update_dep.module("bundle"),
            .fw_update_pipeline = fw_update_dep.module("pipeline"),
            .fw_reflow_v2 = deps.get("fw_reflow").?.artifact("fw_reflow_v2"),
            .fw_core_mod = deps.get("fw_core").?.module("fw_core"),
            .ra8_freestanding_prefixed_mod = core_prefixed_dep.module("ra8_freestanding"),
            .ra8_board_ek_ra8d2_mod = deps.get("ra8_board_ek_ra8d2").?.module("ra8_board_ek_ra8d2"),
            .epub_mod = deps.get("fw_epub").?.module("fw_epub"),
            .jof_mod = deps.get("fw_jof").?.module("fw_jof"),
            .compress_mod = deps.get("fw_compress").?.module("fw_compress"),
            .deflate_mod = deps.get("fw_deflate").?.module("fw_deflate"),
            .imgdec_mod = deps.get("fw_imgdec").?.module("fw_imgdec"),
            .jpeg_mod = deps.get("fw_jpeg").?.module("fw_jpeg"),
            .unarch_mod = deps.get("fw_unarch").?.module("fw_unarch"),
            .mem_mod = deps.get("fw_mem").?.module("fw_mem"),
            .fs_mod = deps.get("fw_fs").?.module("fw_fs"),
            .fw_fs_mod = deps.get("fw_fs").?.module("fw_fs"),
            .fw_gfx_mod = deps.get("fw_gfx").?.module("fw_gfx"),
            .fw_mem_mod = deps.get("fw_mem").?.module("fw_mem"),
            .fw_imgdec_mod = deps.get("fw_imgdec").?.module("fw_imgdec"),
            .fw_jpeg_mod = deps.get("fw_jpeg").?.module("fw_jpeg"),
            .fw_deflate_mod = deps.get("fw_deflate").?.module("fw_deflate"),
            .fw_jof_mod = deps.get("fw_jof").?.module("fw_jof"),
            .widget_paint_abi_mod = deps.get("fw_widget").?.module("widget_paint_abi"),
            .sdmmc_mod = deps.get("ra8_sdmmc_spi").?.module("ra8_sdmmc_spi"),
            .book_mod = deps.get("fw_book").?.module("fw_book"),
            .zoom_mod = deps.get("fw_zoom").?.module("fw_zoom"),
            .comic_mod = deps.get("fw_comic").?.module("fw_comic"),
            .rabook_compile_mod = deps.get("fw_rabook_compile").?.module("fw_rabook_compile"),
            .rabook_parity_fixtures_mod = deps.get("fw_rabook_compile").?.module("rabook_parity_fixtures"),
            .rabook_import_mod = deps.get("fw_rabook_import").?.module("fw_rabook_import"),
            .reflow_mod = deps.get("fw_reflow").?.module("fw_reflow"),
            .reflow_v2_mod = deps.get("fw_reflow").?.module("fw_reflow_v2"),
            .ra8_hal_mod = deps.get("ra8_hal").?.module("ra8_hal"),
            .ra8_regs_mod = deps.get("ra8_hal").?.module("ra8_regs"),
            .fw_xml_mod = deps.get("fw_xml").?.module("fw_xml"),
            .ra8_io_mod = deps.get("ra8_io").?.module("ra8_io"),
            .ra8_usb_pal_mod = deps.get("ra8_usb_pal").?.module("ra8_usb_pal"),
            .fw_translate_mod = deps.get("fw_translate").?.module("fw_translate"),
        };
    }

    /// Wire native Zig firmware facade imports into host-compiled example modules.
    pub fn addHostFirmwareImports(self: ZigArchives, mod: *std.Build.Module) void {
        mod.addImport("fw_core", self.fw_core_mod);
        mod.addImport("ra8_board", self.ra8_board_ek_ra8d2_mod);
        mod.addImport("ra8_board_ek_ra8d2", self.ra8_board_ek_ra8d2_mod);
        mod.addImport("ra8_hal", self.ra8_hal_mod);
        mod.addImport("ra8_regs", self.ra8_regs_mod);
        mod.addImport("ra8_io", self.ra8_io_mod);
        mod.addImport("ra8_usb_pal", self.ra8_usb_pal_mod);
        mod.addImport("fw_gfx", self.fw_gfx_mod);
        mod.addImport("fw_mem", self.fw_mem_mod);
        mod.addImport("fw_fs", self.fw_fs_mod);
        mod.addImport("fw_translate", self.fw_translate_mod);
    }

    /// Link all standard host Zig archives (plus c6link protobuf soup) into `mod`.
    pub fn linkAll(self: ZigArchives, mod: *std.Build.Module) void {
        for (self.standard) |lib| {
            mod.linkLibrary(lib);
        }
    }

    /// Link all standard host Zig archives, swapping `fw_reflow_parse` (v1)
    /// for `fw_reflow_v2` (fw_layout-backed v2).
    pub fn linkAllReflowV2(self: ZigArchives, mod: *std.Build.Module) void {
        for (self.standard) |lib| {
            if (std.mem.eql(u8, lib.name, "fw_reflow_parse")) {
                mod.linkLibrary(self.fw_reflow_v2);
            } else {
                mod.linkLibrary(lib);
            }
        }
    }
};
