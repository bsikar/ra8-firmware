// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Auto-discovery catalog and per-test metadata for standard host C unit tests.
//!
//! Mirrors `tests/cmake/unit_tests.cmake`, `tests/cmake/test_modules.cmake`,
//! and `tests/cmake/tests_if_seams.cmake`.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");

pub const TestEntry = struct {
    /// Logical test name (basename without `.c`).
    name: []const u8,
    /// Top-level suite selector name (`core`, `if`, `security`, `hal`, `apps`, etc.).
    suite: []const u8,
    /// Consolidated runner module name (e.g. `ra8_tests_core`, `ra8_tests_storage_io`).
    module: []const u8,
    /// Path to test `.c` source relative to `tests/`.
    source_path: []const u8,
    /// Optional unit-local `inc/` directory (if `<dir>/src/` has a sibling `inc/`).
    unit_inc_dir: ?[]const u8 = null,
    /// Extra production/fixture `.c` sources required by this test (relative to `tests/`).
    extra_sources: []const []const u8 = &.{},
    /// Extra include directories required by this test (relative to `tests/`).
    extra_include_dirs: []const []const u8 = &.{},
    /// Extra `-D...` compile definitions for this test's translation unit.
    extra_defines: []const []const u8 = &.{},
    /// Linker `--wrap=<sym>` symbols (forces standalone link via `zig cc`).
    wrap_symbols: []const []const u8 = &.{},
    /// Whether this test must link `ra8_board_ra8p1_prefixed`.
    needs_ra8p1_prefixed: bool = false,
    /// Whether this test must stay a standalone executable instead of consolidating.
    standalone: bool = false,
};

/// Standard domain directories under `tests/<domain>/src/test_*.c`.
pub const domain_suites = [_][]const u8{
    "bench",
    "core",
    "graphics",
    "hal",
    "if",
    "misc",
    "mocks",
    "net",
    "security",
    "storage",
    "usb",
    "wireless",
};

/// Tests excluded from the standard auto-glob (handled by `special_tests.zig`
/// or coverage-only / ABI fixture targets).
const excluded_tests = [_][]const u8{
    "test_coverage_compile_all",
    "test_psa_real_kat",
    "test_ra8_cache_store",
    "test_lx_fs_backend",
    "test_lx_fs_vfs_e2e",
    "test_vfs_port_demo_consumer",
    "test_ra8_freestanding",
    "test_ra8_rand_stub",
    "test_cache_store_demo",
    "test_mbedtls_psa_rng",
    "test_ra8_npu",
    "test_ra8_npu_loader",
    "test_ra8_c6link",
    "test_ra8_c6link_session",
    "test_ra8_c6link_transport",
    "test_ra8_c6link_wire",
    "test_ra8_ble_c6link",
    "test_app_c6_ble_hci",
    "test_app_c6_ble_nimble",
    "test_ra8_wifi_c6link",
    "test_app_wifi_hal_join",
    "test_c_consumer",
    "test_abi_fixture",
};

/// Tests that must compile and run as standalone executables rather than inside
/// a consolidated module runner (matching `RA8_STANDALONE_TESTS` in `test_modules.cmake`).
const standalone_tests = [_][]const u8{
    "test_ra8_nsc_periph_init_cov",
    "test_ra8_board_ra8p1_cov",
    "test_fw_if_fs_posix_raw",
    "test_ra8_crashlog",
    "test_ra8_exception",
    "test_ra8_sbrk_trap_cov",
    "test_ra8_ota",
    "test_ra8_host",
    "test_fw_if_fs",
    "test_ra8_io_stream_posix",
    "test_ra8_usb_role_flip",
    "test_ra8_flash_config_cov",
};

const posix_fs_sources = [_][]const u8{
    "../port/posix/src/fw_if_fs_posix.c",
    "../port/posix/src/fw_if_fs_posix_bind.c",
    "../port/posix/src/fw_if_fs_posix_common.c",
    "../port/posix/src/fw_if_fs_posix_stream.c",
};

const posix_include_dirs = [_][]const u8{
    "../port/posix/inc",
    "../port/posix/src",
};

const ra8p1_wrap_symbols = [_][]const u8{
    "ra8_cgc_get_clock_hz",
    "ra8_gpio_output_init",
    "ra8_gpio_input_init",
    "ra8_gpio_write",
    "ra8_gpio_toggle",
    "ra8_gpio_read",
    "ra8_icu_configure_irq_pin",
    "ra8_isr_register",
    "ra8_pfs_route_peripheral",
    "ra8_sci_init",
    "ra8_sci_write_polling",
    "ra8_sci_getc_polling",
    "ra8_sci_flush",
};

const nsc_wrap_symbols = [_][]const u8{
    "ra8_pwr_init",
    "ra8_isr_init",
    "ra8_dma_init",
};

/// Discover all standard host C unit tests across `tests/<domain>/src/`,
/// `apps/board/stand_alone/*/tests/src/`, `apps/shared_libs/*/tests/src/`,
/// and `examples/ek_ra8d2/common/network_provision/tests/src/`.
pub fn discover(b: *std.Build, target: std.Build.ResolvedTarget) []const TestEntry {
    var list: std.ArrayList(TestEntry) = .empty;

    for (domain_suites) |domain| {
        const src_dir = b.fmt("{s}/src", .{domain});
        const inc_dir = b.fmt("{s}/inc", .{domain});
        const unit_inc: ?[]const u8 = if (fs_glob.dirExists(b, inc_dir)) inc_dir else null;
        const files = fs_glob.globPrefixSuffix(b, src_dir, "test_", ".c");
        for (files) |fname| {
            const name = fname[0 .. fname.len - 2];
            if (fs_glob.containsString(&excluded_tests, name)) continue;
            const mod_name = moduleNameForDomainTest(b, domain, name);
            var entry: TestEntry = .{
                .name = name,
                .suite = domain,
                .module = mod_name,
                .source_path = b.fmt("{s}/{s}", .{ src_dir, fname }),
                .unit_inc_dir = unit_inc,
                .standalone = fs_glob.containsString(&standalone_tests, name),
            };
            applyTestOverrides(b, target, &entry);
            list.append(b.allocator, entry) catch @panic("OOM");
        }
    }

    // apps/board/stand_alone/*/tests/src/test_*.c
    const board_apps = fs_glob.listSubdirs(b, "../apps/board/stand_alone");
    for (board_apps) |app_name| {
        const src_dir = b.fmt("../apps/board/stand_alone/{s}/tests/src", .{app_name});
        const inc_dir = b.fmt("../apps/board/stand_alone/{s}/tests/inc", .{app_name});
        const unit_inc: ?[]const u8 = if (fs_glob.dirExists(b, inc_dir)) inc_dir else null;
        const files = fs_glob.globPrefixSuffix(b, src_dir, "test_", ".c");
        for (files) |fname| {
            const name = fname[0 .. fname.len - 2];
            if (fs_glob.containsString(&excluded_tests, name)) continue;
            var entry: TestEntry = .{
                .name = name,
                .suite = b.fmt("board_{s}", .{app_name}),
                .module = b.fmt("ra8_tests_board_{s}", .{app_name}),
                .source_path = b.fmt("{s}/{s}", .{ src_dir, fname }),
                .unit_inc_dir = unit_inc,
                .standalone = fs_glob.containsString(&standalone_tests, name),
            };
            applyTestOverrides(b, target, &entry);
            list.append(b.allocator, entry) catch @panic("OOM");
        }
    }

    // apps/shared_libs/*/tests/src/test_*.c
    const shared_libs = fs_glob.listSubdirs(b, "../apps/shared_libs");
    for (shared_libs) |lib_name| {
        if (std.mem.eql(u8, lib_name, "third_party")) continue;
        const src_dir = b.fmt("../apps/shared_libs/{s}/tests/src", .{lib_name});
        const inc_dir = b.fmt("../apps/shared_libs/{s}/tests/inc", .{lib_name});
        const unit_inc: ?[]const u8 = if (fs_glob.dirExists(b, inc_dir)) inc_dir else null;
        const files = fs_glob.globPrefixSuffix(b, src_dir, "test_", ".c");
        for (files) |fname| {
            const name = fname[0 .. fname.len - 2];
            if (fs_glob.containsString(&excluded_tests, name)) continue;
            var entry: TestEntry = .{
                .name = name,
                .suite = b.fmt("app_{s}", .{lib_name}),
                .module = b.fmt("ra8_tests_app_{s}", .{lib_name}),
                .source_path = b.fmt("{s}/{s}", .{ src_dir, fname }),
                .unit_inc_dir = unit_inc,
                .standalone = fs_glob.containsString(&standalone_tests, name),
            };
            applyTestOverrides(b, target, &entry);
            list.append(b.allocator, entry) catch @panic("OOM");
        }
    }

    // Example-local network provision test (explicitly registered in unit_tests.cmake).
    const net_prov_src = "../examples/ek_ra8d2/common/network_provision/tests/src/test_ra8_net_provision.c";
    if (fs_glob.fileExists(b, net_prov_src)) {
        var entry: TestEntry = .{
            .name = "test_ra8_net_provision",
            .suite = "net",
            .module = "ra8_tests_net",
            .source_path = net_prov_src,
            .extra_sources = &.{"../examples/ek_ra8d2/common/network_provision/src/ra8_net_provision.c"},
            .extra_include_dirs = &.{"../examples/ek_ra8d2/common/network_provision/inc"},
        };
        applyTestOverrides(b, target, &entry);
        list.append(b.allocator, entry) catch @panic("OOM");
    }

    return list.toOwnedSlice(b.allocator) catch @panic("OOM");
}

/// Check whether a test entry matches the `-Dsuite=<selector>` and `-Dfilter=<substr>` options.
pub fn matchesSelection(entry: TestEntry, suite_opt: []const u8, filter_opt: ?[]const u8) bool {
    if (filter_opt) |needle| {
        if (needle.len > 0 and std.mem.indexOf(u8, entry.name, needle) == null) return false;
    }
    if (std.mem.eql(u8, suite_opt, "all")) return true;
    if (std.mem.eql(u8, suite_opt, "apps")) {
        return std.mem.startsWith(u8, entry.suite, "app_") or
            std.mem.startsWith(u8, entry.suite, "board_");
    }
    return std.mem.eql(u8, entry.suite, suite_opt);
}

fn moduleNameForDomainTest(b: *std.Build, domain: []const u8, name: []const u8) []const u8 {
    if (std.mem.eql(u8, domain, "storage")) {
        if (std.mem.startsWith(u8, name, "test_ra8_io_")) return "ra8_tests_storage_io";
        if (std.mem.startsWith(u8, name, "test_ra8_fs")) return "ra8_tests_storage_fs";
    }
    return b.fmt("ra8_tests_{s}", .{domain});
}

fn applyTestOverrides(b: *std.Build, target: std.Build.ResolvedTarget, e: *TestEntry) void {
    const n = e.name;
    if (std.mem.eql(u8, n, "test_stub_crypto_gate")) {
        e.extra_defines = &.{"-DRA8_INSECURE_STUB_CRYPTO"};
    } else if (std.mem.eql(u8, n, "test_ra8_nsc_periph_init_cov")) {
        e.wrap_symbols = &nsc_wrap_symbols;
    } else if (std.mem.eql(u8, n, "test_ra8_board_ra8p1_cov")) {
        e.needs_ra8p1_prefixed = true;
        e.extra_include_dirs = &.{"../libs/ra8_board_ra8p1/inc"};
        e.wrap_symbols = &ra8p1_wrap_symbols;
    } else if (std.mem.eql(u8, n, "test_fw_os") or
        std.mem.eql(u8, n, "test_ra8_wdt_supervisor") or
        std.mem.eql(u8, n, "test_ra8_wdt_supervisor_cov") or
        std.mem.eql(u8, n, "test_ra8_wdt_supervisor_extended") or
        std.mem.eql(u8, n, "test_ra8_wdt_supervisor_rtos_err"))
    {
        e.extra_sources = &.{"support/src/fw_os_host_test.c"};
    } else if (std.mem.eql(u8, n, "test_fw_if_fs")) {
        e.extra_sources = &.{
            "misc/src/fw_if_fs_posix_cases_test.c",
            "misc/src/fw_if_fs_posix_root_test.c",
            "support/src/fw_if_fs_contract_test.c",
            "support/src/fw_if_fs_cursor_test.c",
            "../port/posix/src/fw_if_fs_posix.c",
            "../port/posix/src/fw_if_fs_posix_bind.c",
            "../port/posix/src/fw_if_fs_posix_common.c",
            "../port/posix/src/fw_if_fs_posix_stream.c",
        };
        e.extra_include_dirs = &posix_include_dirs;
    } else if (std.mem.eql(u8, n, "test_fw_if_fs_posix_raw")) {
        e.extra_sources = &posix_fs_sources;
        e.extra_include_dirs = &posix_include_dirs;
        if (target.result.os.tag == .linux) {
            e.extra_defines = &.{ "-DRA8_POSIX_TEST", "-DRA8_POSIX_CLOSE_WRAP_TEST" };
            e.wrap_symbols = &.{"close"};
        } else {
            e.extra_defines = &.{"-DRA8_POSIX_TEST"};
        }
    } else if (std.mem.eql(u8, n, "test_ra8_host")) {
        e.extra_sources = &.{
            "../port/posix/src/ra8_host.c",
            "../port/posix/src/ra8_io_stream_posix.c",
            "../port/posix/src/fw_if_fs_posix.c",
            "../port/posix/src/fw_if_fs_posix_bind.c",
            "../port/posix/src/fw_if_fs_posix_common.c",
            "../port/posix/src/fw_if_fs_posix_stream.c",
        };
        e.extra_include_dirs = &posix_include_dirs;
        e.extra_defines = &.{"-D_GNU_SOURCE"};
    } else if (std.mem.eql(u8, n, "test_ra8_io_stream_posix")) {
        e.extra_sources = &.{"../port/posix/src/ra8_io_stream_posix.c"};
        e.extra_include_dirs = &posix_include_dirs;
    } else if (std.mem.eql(u8, n, "test_book_stream") or std.mem.eql(u8, n, "test_book_stream_mcdc")) {
        e.extra_sources = &.{"../apps/shared_libs/book/tests/src/book_stream_fixture.c"};
        e.extra_include_dirs = &.{"../apps/shared_libs/book/src"};
    } else if (std.mem.eql(u8, n, "test_xml")) {
        e.extra_include_dirs = &.{"../apps/shared_libs/xml/src"};
    } else if (std.mem.eql(u8, n, "test_rabook_compile") or std.mem.eql(u8, n, "test_rabook_compile_stream")) {
        e.extra_sources = &.{"../apps/shared_libs/rabook_compile/tests/src/rabook_compile_test_fixture.c"};
    } else if (std.mem.eql(u8, n, "test_comic_cbt")) {
        e.extra_include_dirs = &.{"../apps/shared_libs/unarch/tests/inc"};
    } else if (std.mem.eql(u8, n, "test_rabook_import_streamed") or std.mem.eql(u8, n, "test_rabook_import_m33")) {
        e.extra_include_dirs = &.{"../apps/shared_libs/rabook_compile/tests/inc"};
    } else if (std.mem.eql(u8, n, "test_ra8_mkbookimg_names")) {
        e.extra_include_dirs = &.{"../tools/mkbookimg/inc"};
    } else if (std.mem.eql(u8, n, "test_ereader_pageturn")) {
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hw_validated/hil/ereader_ui/inc"};
    } else if (std.mem.eql(u8, n, "test_ereader_panel")) {
        e.extra_sources = &.{"../apps/board/stand_alone/ereader/src/er_panel.c"};
        e.extra_include_dirs = &.{"../apps/board/stand_alone/ereader/inc"};
    } else if (std.mem.eql(u8, n, "test_ereader_lowpower")) {
        e.extra_sources = &.{"../apps/board/stand_alone/ereader/src/er_lowpower.c"};
        e.extra_include_dirs = &.{"../apps/board/stand_alone/ereader/inc"};
    } else if (std.mem.eql(u8, n, "test_ereader_render_accel")) {
        e.extra_sources = &.{"../apps/board/stand_alone/ereader/src/er_render_accel.c"};
        e.extra_include_dirs = &.{"../apps/board/stand_alone/ereader/inc"};
    } else if (std.mem.eql(u8, n, "test_ra8_shelf_classify") or std.mem.eql(u8, n, "test_app_ereader_shelf_comic")) {
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hil_needs_revalidation/ereader_shelf/inc"};
    } else if (std.mem.eql(u8, n, "test_app_ereader_manga")) {
        e.extra_sources = &.{
            "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_reader.c",
            "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate.c",
        };
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hw_pending/ereader_manga/inc"};
    } else if (std.mem.eql(u8, n, "test_app_ereader_manga_translate")) {
        e.extra_sources = &.{
            "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_reader.c",
            "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate.c",
            "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate_fixture.c",
        };
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hw_pending/ereader_manga/inc"};
    } else if (std.mem.eql(u8, n, "test_app_translate_eval_e2e")) {
        e.extra_sources = &.{
            "../examples/ek_ra8d2/hw_pending/translate_eval_e2e/src/translate_e2e_core.c",
            "../examples/ek_ra8d2/hw_pending/translate_eval_e2e/src/translate_e2e_fixture.c",
        };
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hw_pending/translate_eval_e2e/inc"};
    } else if (std.mem.eql(u8, n, "test_app_usb_cdc_echo")) {
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hw_validated/manual/usb_cdc_echo/inc"};
    } else if (std.mem.eql(u8, n, "test_app_usb_printer_vendor")) {
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hw_pending/manual/usb_printer_vendor/inc"};
    } else if (std.mem.eql(u8, n, "test_ra8p1_ereader_budget")) {
        e.extra_include_dirs = &.{"../libs/ra8_board_ra8p1/inc"};
    } else if (std.mem.eql(u8, n, "test_ra8_usb_role_flip")) {
        e.extra_include_dirs = &.{
            "../examples/ek_ra8d2/hw_pending/usb_role_flip/inc",
            "../examples/ek_ra8d2/hw_pending/usb_role_flip/src",
        };
    } else if (std.mem.eql(u8, n, "test_app_ereader_zoom")) {
        e.extra_sources = &.{"../examples/ek_ra8d2/hw_pending/ereader_zoom/src/ez_scene.c"};
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hw_pending/ereader_zoom/inc"};
    } else if (std.mem.eql(u8, n, "test_app_blink_m33_hal")) {
        e.extra_include_dirs = &.{"../examples/ek_ra8d2/hw_pending/blink_m33_hal/inc"};
    }
    _ = b;
}
