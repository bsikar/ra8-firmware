// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `net` and `wireless` test suites ported from C (`RA8FW-1572`).

const std = @import("std");
const Translator = @import("translate_c").Translator;
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");
const special_wireless_cxx = @import("special_wireless_cxx.zig");

const SuiteSpec = struct {
    suite: []const u8,
    extra_suite: ?[]const u8 = null,
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    extra_c_sources: []const []const u8 = &.{},
    needs_c6link: bool = false,
    needs_nimble: bool = false,
    wrap_symbols: []const []const u8 = &.{},
};

const nsc_wrap_symbols = [_][]const u8{ "ra8_pwr_init", "ra8_isr_init", "ra8_dma_init" };

const specs = [_]SuiteSpec{
    .{
        .suite = "net",
        .name = "test_ra8_layer3_switch",
        .root_source = "net/tests/ra8_layer3_switch_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_layer3_switch.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_net_provision",
        .root_source = "net/tests/ra8_net_provision_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_net_provision.h"
        \\
        ,
        .extra_include_dirs = &.{"../examples/ek_ra8d2/common/network_provision/inc"},
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc",
        .root_source = "net/tests/ra8_nsc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_eth.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_fake_xspi_flash.h"
        \\#include "ra8_io_netif.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_net_pal.h"
        \\#include "ra8_nsc.h"
        \\#include "ra8_ospi_regs.h"
        \\#include "ra8_xspi.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_comms",
        .root_source = "net/tests/ra8_nsc_comms_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_nsc_comms.h"
        \\#include "ra8_sci.h"
        \\#include "ra8_sci_regs.h"
        \\#include "ra8_spi.h"
        \\#include "ra8_spi_regs.h"
        \\#include "ra8_usb.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_drw",
        .root_source = "net/tests/ra8_nsc_drw_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_drw.h"
        \\#include "ra8_drw_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_nsc_drw.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_dualcore",
        .root_source = "net/tests/ra8_nsc_dualcore_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_dual_core.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_hw_err.h"
        \\#include "ra8_ipc.h"
        \\#include "ra8_lpm.h"
        \\#include "ra8_nsc_dualcore.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_eth",
        .root_source = "net/tests/ra8_nsc_eth_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_net_pal.h"
        \\#include "ra8_nsc.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_io",
        .root_source = "net/tests/ra8_nsc_io_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_acmphs.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_crc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_glcdc.h"
        \\#include "ra8_gpt.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_nsc_io.h"
        \\#include "ra8_pin_validator.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_lpm",
        .root_source = "net/tests/ra8_nsc_lpm_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_lpm.h"
        \\#include "ra8_lpm_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_nsc.h"
        \\#include "ra8_ulpt_regs.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_ota",
        .root_source = "net/tests/ra8_nsc_ota_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ota_commit.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_nsc.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_periph_init_cov",
        .root_source = "net/tests/ra8_nsc_periph_init_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_nsc.h"
        \\
        ,
        .wrap_symbols = &nsc_wrap_symbols,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_wdt",
        .root_source = "net/tests/ra8_nsc_wdt_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_nsc.h"
        \\#include "ra8_wdt.h"
        \\#include "ra8_wdt_regs.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_xspi",
        .root_source = "net/tests/ra8_nsc_xspi_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_nsc.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_rmac",
        .root_source = "net/tests/ra8_rmac_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rmac.h"
        \\#include "ra8_rmac_regs.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_rmac_mdio",
        .root_source = "net/tests/ra8_rmac_mdio_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rmac.h"
        \\#include "ra8_rmac_regs.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_rmac_mgmt_cov",
        .root_source = "net/tests/ra8_rmac_mgmt_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rmac.h"
        \\#include "ra8_rmac_regs.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_rmac_phy",
        .root_source = "net/tests/ra8_rmac_phy_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_rmac_phy.h"
        \\#include "ra8_rmac_phy_internal.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_rmac_phy_cov",
        .root_source = "net/tests/ra8_rmac_phy_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_rmac_phy.h"
        \\
        ,
    },
    .{
        .suite = "net",
        .name = "test_ra8_tsn",
        .root_source = "net/tests/ra8_tsn_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_tsn.h"
        \\#include "ra8_tsn_regs.h"
        \\
        ,
    },
    .{
        .suite = "wireless",
        .name = "test_ra8_tls",
        .root_source = "wireless/tests/ra8_tls_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_tls.h"
        \\
        ,
    },
    .{
        .suite = "wireless",
        .name = "test_ra8_tls_net",
        .root_source = "wireless/tests/ra8_tls_net_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_net_pal.h"
        \\#include "ra8_tls.h"
        \\
        ,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_c6link_wire",
        .root_source = "wireless/tests/ra8_c6link_wire_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6link_internal.h"
        \\#include "esp_hosted_rpc.pb-c.h"
        \\#include "esp_hosted_transport_init.h"
        \\#include "protobuf-c/protobuf-c.h"
        \\
        ,
        .needs_c6link = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_c6link",
        .root_source = "wireless/tests/ra8_c6link_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6link_internal.h"
        \\#include "ra8_c6link_wifi.h"
        \\#include "ra8_c6_model.h"
        \\#include "ra8_c6link_model_test_internal.h"
        \\#include "esp_hosted_transport_init.h"
        \\#include "idf_compat/esp_err.h"
        \\
        ,
        .extra_include_dirs = &.{"wireless/inc"},
        .extra_c_sources = &.{},
        .needs_c6link = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_ble_c6link",
        .root_source = "wireless/tests/ra8_ble_c6link_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_ble.h"
        \\#include "ra8_ble_internal.h"
        \\#include "ble_hci_c6link.h"
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6_model.h"
        \\#include "ra8_c6link_model_test_internal.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "esp_hosted_rpc.pb-c.h"
        \\
        ,
        .extra_include_dirs = &.{"../port/nimble/inc"},
        .extra_c_sources = &.{},
        .needs_c6link = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_app_c6_ble_hci",
        .root_source = "wireless/tests/app_c6_ble_hci_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_ble.h"
        \\#include "ble_hci_c6link.h"
        \\#include "c6_ble_hci.h"
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6_model.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
        .extra_include_dirs = &.{
            "../port/nimble/inc",
            "../examples/ek_ra8d2/hw_validated/c6/c6_ble_hci/inc",
        },
        .extra_c_sources = &.{
            "../examples/ek_ra8d2/hw_validated/c6/c6_ble_hci/src/c6_ble_core.zig",
        },
        .needs_c6link = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_app_c6_ble_nimble",
        .root_source = "wireless/tests/app_c6_ble_nimble_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_ble.h"
        \\#include "ra8_ble_internal.h"
        \\#include "ble_hci_c6link.h"
        \\#include "ble_hci_ra8_ble.h"
        \\#include "c6_ble_nimble.h"
        \\#include "nimble/nimble_npl.h"
        \\#include "nimble/nimble_port.h"
        \\#include "nimble_port_alloc.h"
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6_model.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
        .extra_include_dirs = &.{
            "wireless/inc/nimble_host",
            "../examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble/inc",
            "../port/nimble/inc",
        },
        .extra_c_sources = &.{
            "../examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble/src/c6_ble_nimble_core.zig",
        },
        .needs_c6link = true,
        .needs_nimble = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "wifi",
        .name = "test_ra8_wifi_c6link",
        .root_source = "wireless/tests/ra8_wifi_c6link_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_wifi.h"
        \\#include "ra8_wifi_backend.h"
        \\#include "ra8_wifi_c6link.h"
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6link_wifi.h"
        \\#include "ra8_c6_model.h"
        \\#include "esp_hosted_rpc.pb-c.h"
        \\
        ,
        .extra_include_dirs = &.{
            "../libs/ra8_wifi/inc",
            "../libs/ra8_wifi/src",
        },
        .extra_c_sources = &.{},
        .needs_c6link = true,
    },
};

const nimble_inc_subdirs = [_][]const u8{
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

fn translateHeaders(
    b: *std.Build,
    ctx: special.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    nimble_opt: ?*std.Build.Dependency,
    spec: SuiteSpec,
    idx: usize,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("wnet_{d}_c_api.h", .{idx}), spec.headers);
    const translator: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr_file,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = false,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    for (spec.extra_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.common_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    if (spec.needs_c6link) {
        for (paths.esp_hosted_include_subdirs) |sub| translator.addIncludePath(ctx.bundle.esp_hosted.path(sub));
        translator.addIncludePath(b.path("../libs/ra8_c6link/inc"));
        translator.addIncludePath(b.path("../libs/ra8_c6link/src"));
        translator.addIncludePath(ctx.bundle.protobuf_c.path("."));
    }
    if (spec.needs_nimble) {
        if (nimble_opt) |nimble| {
            for (nimble_inc_subdirs) |sub| translator.addIncludePath(nimble.path(sub));
        }
    }
    return translator.mod;
}

pub fn wireWirelessNetSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    var wanted_any = false;
    for (specs) |spec| {
        const suites: []const []const u8 = if (spec.extra_suite) |es| &.{ spec.suite, es } else &.{spec.suite};
        if (special.matchesAnySuite(ctx, spec.name, suites)) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    const nimble_opt = b.lazyDependency("nimble", .{});
    var nimble_lib: ?*std.Build.Step.Compile = null;
    var count: usize = 0;

    for (specs, 0..) |spec, idx| {
        const suites: []const []const u8 = if (spec.extra_suite) |es| &.{ spec.suite, es } else &.{spec.suite};
        if (!special.matchesAnySuite(ctx, spec.name, suites)) continue;
        if (spec.needs_nimble and nimble_opt == null) continue;
        if (spec.needs_nimble and nimble_lib == null) {
            nimble_lib = special_wireless_cxx.buildNimbleHostLib(b, ctx.target, ctx.c_optimize, nimble_opt.?);
        }

        const c_mod = translateHeaders(b, ctx, translate_c_dep, nimble_opt, spec, idx);
        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("c", c_mod);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);

        for (spec.extra_include_dirs) |dir| test_mod.addIncludePath(b.path(dir));
        paths.addCommonIncludes(b, test_mod, ctx.bundle.esp_hosted);
        if (spec.needs_c6link) {
            test_mod.addIncludePath(b.path("../libs/ra8_c6link/inc"));
            test_mod.addIncludePath(b.path("../libs/ra8_c6link/src"));
            test_mod.addIncludePath(ctx.bundle.protobuf_c.path("."));
            const c6_c = fs_glob.globBySuffix(b, "../libs/ra8_c6link/src", ".c", false, &.{});
            if (c6_c.len > 0) {
                test_mod.addCSourceFiles(.{ .root = b.path("../libs/ra8_c6link/src"), .files = c6_c, .flags = &paths.special_test_c_flags });
            }
        }
        if (spec.needs_nimble) {
            for (nimble_inc_subdirs) |sub| test_mod.addIncludePath(nimble_opt.?.path(sub));
        }
        for (spec.extra_c_sources) |src| {
            if (std.mem.endsWith(u8, src, ".zig")) {
                const zmod = b.createModule(.{
                    .root_source_file = b.path(src),
                    .target = ctx.target,
                    .optimize = ctx.c_optimize,
                    .link_libc = true,
                });
                const zobj = b.addObject(.{
                    .name = b.fmt("wnet_zig_{s}_{d}", .{ std.fs.path.stem(src), idx }),
                    .root_module = zmod,
                    .use_llvm = true,
                });
                test_mod.addObject(zobj);
            } else {
                test_mod.addCSourceFile(.{ .file = b.path(src), .flags = &paths.special_test_c_flags });
            }
        }

        if (spec.wrap_symbols.len > 0) {
            const obj = b.addObject(.{ .name = b.fmt("{s}_obj", .{spec.name}), .root_module = test_mod });
            const link_cmd = b.addSystemCommand(&.{ b.graph.zig_exe, "cc" });
            if (ctx.target.result.os.tag == .linux) {
                link_cmd.addArgs(&.{ "-no-pie", "-Wl,--image-base=0x70000000" });
            }
            for (spec.wrap_symbols) |sym| link_cmd.addArg(b.fmt("-Wl,--wrap={s}", .{sym}));
            link_cmd.addArg("-o");
            const out_bin = link_cmd.addOutputFileArg(spec.name);
            link_cmd.addArtifactArg(obj);
            link_cmd.addArtifactArg(ctx.bundle.fake_mmap_obj);
            if (ctx.target.result.os.tag == .linux) link_cmd.addArg("-Wl,--start-group");
            link_cmd.addArtifactArg(ctx.bundle.lib);
            link_cmd.addArtifactArg(ctx.bundle.mocks_lib);
            for (ctx.bundle.zig_archives.standard) |archive| link_cmd.addArtifactArg(archive);
            if (ctx.target.result.os.tag == .linux) link_cmd.addArg("-Wl,--end-group");
            link_cmd.addArg("-lm");
            ctx.build_step.dependOn(&link_cmd.step);
            const run_cmd = std.Build.Step.Run.create(b, b.fmt("run {s}", .{spec.name}));
            run_cmd.addFileArg(out_bin);
            ctx.run_step.dependOn(&run_cmd.step);
        } else {
            const exe = b.addTest(.{ .name = spec.name, .root_module = test_mod, .use_llvm = true, .use_lld = true });
            if (spec.needs_c6link) {
                exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_nimble_c6link);
                exe.root_module.linkLibrary(ctx.bundle.support_c6link_model);
                exe.root_module.linkLibrary(ctx.bundle.c6_model);
            }
            if (spec.needs_nimble) {
                if (b.lazyDependency("ra8_nimble_c6link", .{
                    .target = ctx.target,
                    .optimize = ctx.c_optimize,
                    .@"with-host-port" = true,
                })) |hp| {
                    exe.root_module.linkLibrary(hp.artifact("ra8_nimble_host_port"));
                }
                exe.root_module.linkLibrary(nimble_lib.?);
            }
            ctx.bundle.attach(exe, ctx.target);
            ctx.build_step.dependOn(&exe.step);
            ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        }
        special.recordTest(b, ctx.manifest, if (spec.extra_suite) |es| es else spec.suite, spec.name);
        count += 1;
    }
    return count;
}
