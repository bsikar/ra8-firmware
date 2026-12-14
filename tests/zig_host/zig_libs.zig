// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Migrated first-party Zig library archives for the host C unit test build.
//!
//! Instantiates every Zig library dependency once via `b.dependency(...)` and
//! builds the vendored protobuf-c / esp-hosted RPC codec soup required by
//! `ra8_c6link`. Mirrors `tests/cmake/zig_libraries.cmake` and
//! `tests/cmake/zig_link_order.cmake`.

const std = @import("std");

const ArchiveSpec = struct {
    dep: []const u8,
    artifact: []const u8,
};

/// Standard host Zig archives linked by all `ra8_core_hal`-based host tests.
/// Multi-artifact packages (`epub`, `unarch`, `compress`) are fetched once and
/// contribute all of their installed archives.
const standard_archive_specs = [_]ArchiveSpec{
    .{ .dep = "ra8_power_profile", .artifact = "ra8_power_profile" },
    .{ .dep = "ra8_epd_cal", .artifact = "ra8_epd_cal" },
    .{ .dep = "ra8_touch_cal", .artifact = "ra8_touch_cal" },
    .{ .dep = "ra8_devcfg", .artifact = "ra8_devcfg" },
    .{ .dep = "ra8_batt", .artifact = "ra8_batt" },
    .{ .dep = "ra8_translate", .artifact = "ra8_translate" },
    .{ .dep = "ra8_ui", .artifact = "ra8_ui" },
    .{ .dep = "ra8_app", .artifact = "ra8_app" },
    .{ .dep = "ra8_wdt_supervisor", .artifact = "ra8_wdt_supervisor" },
    .{ .dep = "ra8_mpu", .artifact = "ra8_mpu" },
    .{ .dep = "ra8_c6link", .artifact = "ra8_c6link" },
    .{ .dep = "ra8_zig_ble", .artifact = "ra8_nimble_c6link" },
    .{ .dep = "ra8_zig_c6proto", .artifact = "ra8_esp_hosted_host" },
    .{ .dep = "ra8_net_pal", .artifact = "ra8_net_pal" },
    .{ .dep = "ra8_nsc", .artifact = "ra8_nsc" },
    .{ .dep = "ra8_net_provision", .artifact = "ra8_net_provision" },
    .{ .dep = "ra8_lsm6dso", .artifact = "ra8_lsm6dso" },
    .{ .dep = "ra8_board_ek_ra8d2", .artifact = "ra8_board_ek_ra8d2" },
    .{ .dep = "ereader", .artifact = "ereader" },
    .{ .dep = "ra8_hal", .artifact = "ra8_hal" },
    .{ .dep = "rabook_compile", .artifact = "rabook_compile" },
    .{ .dep = "compress", .artifact = "vfs_compress" },
    .{ .dep = "compress", .artifact = "compress" },
    .{ .dep = "zig_deflate", .artifact = "zig_deflate_miniz" },
    .{ .dep = "ra8_io", .artifact = "ra8_io" },
    .{ .dep = "rabook_import", .artifact = "rabook_import" },
    .{ .dep = "ra8_fs", .artifact = "ra8_fs" },
    .{ .dep = "comic", .artifact = "comic" },
    .{ .dep = "epub", .artifact = "ra8_epub" },
    .{ .dep = "epub", .artifact = "ra8_epub_fs" },
    .{ .dep = "epub", .artifact = "ra8_epub_open" },
    .{ .dep = "epub", .artifact = "ra8_epub_chapter" },
    .{ .dep = "epub", .artifact = "ra8_epub_toc" },
    .{ .dep = "epub", .artifact = "ra8_epub_entry" },
    .{ .dep = "epub", .artifact = "ra8_epub_xml" },
    .{ .dep = "epub", .artifact = "ra8_epub_miniz" },
    .{ .dep = "epub", .artifact = "ra8_epub_img_import" },
    .{ .dep = "epub", .artifact = "ra8_epub_img_tiles" },
    .{ .dep = "ra8_usb_pal", .artifact = "ra8_usb_pal" },
    .{ .dep = "ra8_keyboard", .artifact = "ra8_keyboard" },
    .{ .dep = "ra8_audio", .artifact = "ra8_audio" },
    .{ .dep = "ra8_wifi", .artifact = "ra8_wifi" },
    .{ .dep = "ra8_ov5640", .artifact = "ra8_ov5640" },
    .{ .dep = "if_ra8_vfs", .artifact = "if_ra8_vfs" },
    .{ .dep = "ra8_camera", .artifact = "ra8_camera" },
    .{ .dep = "if", .artifact = "if" },
    .{ .dep = "if_ra8_cgc", .artifact = "if_ra8_cgc" },
    .{ .dep = "if_ra8_gpt", .artifact = "if_ra8_gpt" },
    .{ .dep = "ra8_ftl", .artifact = "ra8_ftl" },
    .{ .dep = "ra8_sdmmc_spi", .artifact = "ra8_sdmmc_spi" },
    .{ .dep = "ra8_display_pal", .artifact = "ra8_display_pal" },
    .{ .dep = "ra8_ota", .artifact = "ra8_ota" },
    .{ .dep = "ra8_tz_secure_boot", .artifact = "ra8_tz_secure_boot" },
    .{ .dep = "ra8_rot", .artifact = "ra8_rot" },
    .{ .dep = "ra8_dfu", .artifact = "ra8_dfu_boot" },
    .{ .dep = "ra8_camera_io", .artifact = "ra8_camera_io" },
    .{ .dep = "ra8_xml", .artifact = "ra8_xml" },
    .{ .dep = "xml_reader", .artifact = "xml_reader" },
    .{ .dep = "ra8_net_policy", .artifact = "ra8_net_policy" },
    .{ .dep = "reflow", .artifact = "ra8_reflow_parse" },
    .{ .dep = "webp", .artifact = "webp" },
    .{ .dep = "ra8_imgdec", .artifact = "ra8_imgdec" },
    .{ .dep = "ra8_zig_imgdec", .artifact = "ra8_zig_imgdec_stb" },
    .{ .dep = "ra8_zig_ttf", .artifact = "ra8_zig_ttf_stb_arena" },
    .{ .dep = "ra8_psa_crypto", .artifact = "ra8_psa_crypto" },
    .{ .dep = "ra8_tls", .artifact = "ra8_tls" },
    .{ .dep = "ra8_secure_app", .artifact = "ra8_secure_app" },
    .{ .dep = "ra8_mem", .artifact = "ra8_mem" },
    .{ .dep = "ra8_widget", .artifact = "ra8_widget" },
    .{ .dep = "ra8_box", .artifact = "ra8_box" },
    .{ .dep = "ra8_gfx", .artifact = "ra8_gfx" },
    .{ .dep = "ra8_jpeg", .artifact = "ra8_jpeg" },
    .{ .dep = "ra8_core", .artifact = "ra8_core_zig" },
    .{ .dep = "ra8_arch", .artifact = "ra8_arch" },
    .{ .dep = "jof", .artifact = "jof" },
    .{ .dep = "longstrip", .artifact = "longstrip" },
    .{ .dep = "zoom", .artifact = "zoom" },
    .{ .dep = "book", .artifact = "ra8_book" },
    .{ .dep = "ra8_num", .artifact = "ra8_num" },
    .{ .dep = "unarch", .artifact = "unarch_io" },
    .{ .dep = "unarch", .artifact = "unarch_tar" },
    .{ .dep = "unarch", .artifact = "unarch_gzip" },
    .{ .dep = "unarch", .artifact = "unarch_xz" },
    .{ .dep = "unarch", .artifact = "unarch_xz_pool" },
};

pub const ZigArchives = struct {
    /// All standard host Zig static libraries (including `ra8_modem_at_test_helpers`
    /// and the `ra8_c6link_soup` vendored protobuf archive).
    standard: []const *std.Build.Step.Compile,
    /// `ra8_core` freestanding primitives built with `-Dabi-prefix=ra8_`.
    core_freestanding_prefixed: *std.Build.Step.Compile,
    /// `ra8_board_ra8p1` built with `-Dabi-prefix=ra8p1_test_`.
    board_ra8p1_prefixed: *std.Build.Step.Compile,
    /// `ra8_cache_store` (depends on LevelX symbols, linked only by LevelX suites).
    cache_store: *std.Build.Step.Compile,
    /// Individual named archives needed by standalone/minimal targets.
    ra8_fs: *std.Build.Step.Compile,
    ra8_core_zig: *std.Build.Step.Compile,
    ra8_arch: *std.Build.Step.Compile,
    ra8_io: *std.Build.Step.Compile,
    ra8_mem: *std.Build.Step.Compile,
    fw_if_fs: *std.Build.Step.Compile,
    ra8_posix: *std.Build.Step.Compile,
    ra8_posix_test: *std.Build.Step.Compile,
    ra8_wifi: *std.Build.Step.Compile,
    ra8_nimble_c6link: *std.Build.Step.Compile,
    ra8_zig_ble_dep: *std.Build.Dependency,
    ra8_app: *std.Build.Step.Compile,
    ra8_devcfg: *std.Build.Step.Compile,
    ra8_rot: *std.Build.Step.Compile,
    ra8_dfu_boot: *std.Build.Step.Compile,
    ra8_update_bundle: *std.Build.Module,
    ra8_update_pipeline: *std.Build.Module,
    c6link_soup: *std.Build.Step.Compile,
    ra8_reflow_v2: *std.Build.Step.Compile,
    ra8_core_mod: *std.Build.Module,
    ra8_freestanding_prefixed_mod: *std.Build.Module,
    ra8_board_ek_ra8d2_mod: *std.Build.Module,
    epub_mod: *std.Build.Module,
    rabook_compile_mod: *std.Build.Module,
    rabook_import_mod: *std.Build.Module,
    ra8_hal_mod: *std.Build.Module,

    /// Build the full set of migrated Zig archives and the `ra8_c6link` protobuf soup.
    pub fn init(
        b: *std.Build,
        target: std.Build.ResolvedTarget,
        optimize: std.lang.Optimize,
        c6proto: *std.Build.Dependency,
    ) ZigArchives {
        var deps = std.StringHashMap(*std.Build.Dependency).init(b.allocator);
        var list: std.ArrayList(*std.Build.Step.Compile) = .empty;

        // Test-helper variant of ra8_modem_at (carries both public ABI and priv_modem_* helpers).
        const modem_dep = b.dependency("ra8_modem_at", .{
            .target = target,
            .optimize = optimize,
            .@"test-helpers" = true,
        });
        list.append(b.allocator, modem_dep.artifact("ra8_modem_at_test_helpers")) catch @panic("OOM");

        for (standard_archive_specs) |spec| {
            const gop = deps.getOrPut(spec.dep) catch @panic("OOM");
            if (!gop.found_existing) {
                gop.value_ptr.* = b.dependency(spec.dep, .{
                    .target = target,
                    .optimize = optimize,
                });
            }
            list.append(b.allocator, gop.value_ptr.*.artifact(spec.artifact)) catch @panic("OOM");
        }

        // Vendored protobuf codec + runtime required by ra8_c6link's RPC ABI.
        const c6link_soup = c6proto.artifact("ra8_zig_c6proto_compat");
        list.append(b.allocator, c6link_soup) catch @panic("OOM");

        const core_prefixed_dep = b.dependency("ra8_core", .{
            .target = target,
            .optimize = optimize,
            .@"abi-prefix" = "ra8_",
        });
        const ra8p1_prefixed_dep = b.dependency("ra8_board_ra8p1", .{
            .target = target,
            .optimize = optimize,
            .@"abi-prefix" = "ra8p1_test_",
        });
        const cache_store_dep = b.dependency("ra8_cache_store", .{
            .target = target,
            .optimize = optimize,
        });
        const ra8_posix_dep = b.dependency("ra8_posix", .{
            .target = target,
            .optimize = optimize,
        });
        const ra8_update_dep = b.dependency("ra8_update", .{
            .target = target,
            .optimize = optimize,
        });
        const ra8_posix_test_dep = b.dependency("ra8_posix", .{
            .target = target,
            .optimize = optimize,
            .posix_test = true,
        });

        return .{
            .standard = list.toOwnedSlice(b.allocator) catch @panic("OOM"),
            .core_freestanding_prefixed = core_prefixed_dep.artifact("ra8_core"),
            .board_ra8p1_prefixed = ra8p1_prefixed_dep.artifact("ra8_board_ra8p1"),
            .cache_store = cache_store_dep.artifact("ra8_cache_store"),
            .ra8_fs = deps.get("ra8_fs").?.artifact("ra8_fs"),
            .ra8_core_zig = deps.get("ra8_core").?.artifact("ra8_core_zig"),
            .ra8_arch = deps.get("ra8_arch").?.artifact("ra8_arch"),
            .ra8_io = deps.get("ra8_io").?.artifact("ra8_io"),
            .ra8_mem = deps.get("ra8_mem").?.artifact("ra8_mem"),
            .fw_if_fs = deps.get("if").?.artifact("if"),
            .ra8_posix = ra8_posix_dep.artifact("ra8_posix"),
            .ra8_posix_test = ra8_posix_test_dep.artifact("ra8_posix"),
            .ra8_wifi = deps.get("ra8_wifi").?.artifact("ra8_wifi"),
            .ra8_nimble_c6link = deps.get("ra8_zig_ble").?.artifact("ra8_nimble_c6link"),
            .ra8_zig_ble_dep = deps.get("ra8_zig_ble").?,
            .ra8_app = deps.get("ra8_app").?.artifact("ra8_app"),
            .ra8_devcfg = deps.get("ra8_devcfg").?.artifact("ra8_devcfg"),
            .ra8_rot = deps.get("ra8_rot").?.artifact("ra8_rot"),
            .ra8_dfu_boot = deps.get("ra8_dfu").?.artifact("ra8_dfu_boot"),
            .ra8_update_bundle = ra8_update_dep.module("bundle"),
            .ra8_update_pipeline = ra8_update_dep.module("pipeline"),
            .c6link_soup = c6link_soup,
            .ra8_reflow_v2 = deps.get("reflow").?.artifact("ra8_reflow_v2"),
            .ra8_core_mod = deps.get("ra8_core").?.module("ra8_core"),
            .ra8_freestanding_prefixed_mod = core_prefixed_dep.module("ra8_freestanding"),
            .ra8_board_ek_ra8d2_mod = deps.get("ra8_board_ek_ra8d2").?.module("ra8_board_ek_ra8d2"),
            .epub_mod = deps.get("epub").?.module("epub"),
            .rabook_compile_mod = deps.get("rabook_compile").?.module("rabook_compile"),
            .rabook_import_mod = deps.get("rabook_import").?.module("rabook_import"),
            .ra8_hal_mod = deps.get("ra8_hal").?.module("ra8_hal"),
        };
    }

    /// Link all standard host Zig archives (plus c6link protobuf soup) into `mod`.
    pub fn linkAll(self: ZigArchives, mod: *std.Build.Module) void {
        for (self.standard) |lib| {
            mod.linkLibrary(lib);
        }
    }

    /// Link all standard host Zig archives, swapping `ra8_reflow_parse` (v1)
    /// for `ra8_reflow_v2` (zig_layout-backed v2).
    pub fn linkAllReflowV2(self: ZigArchives, mod: *std.Build.Module) void {
        for (self.standard) |lib| {
            if (std.mem.eql(u8, lib.name, "ra8_reflow_parse")) {
                mod.linkLibrary(self.ra8_reflow_v2);
            } else {
                mod.linkLibrary(lib);
            }
        }
    }
};
