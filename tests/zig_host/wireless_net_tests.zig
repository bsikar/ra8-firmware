// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `net` and `wireless` test suites.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    suite: []const u8,
    extra_suite: ?[]const u8 = null,
    name: []const u8,
    root_source: []const u8,
    zig_imports: []const struct { name: []const u8, path: []const u8 } = &.{},
    needs_c6link: bool = false,
    needs_ble: bool = false,
    needs_nimble: bool = false,
};

const specs = [_]SuiteSpec{
    .{ .suite = "net", .name = "test_ra8_layer3_switch", .root_source = "net/tests/ra8_layer3_switch.zig" },
    .{
        .suite = "net",
        .name = "test_ra8_net_provision",
        .root_source = "net/tests/ra8_net_provision.zig",
    },
    .{ .suite = "net", .name = "test_ra8_nsc", .root_source = "net/tests/ra8_nsc.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_comms", .root_source = "net/tests/ra8_nsc_comms.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_drw", .root_source = "net/tests/ra8_nsc_drw.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_dualcore", .root_source = "net/tests/ra8_nsc_dualcore.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_eth", .root_source = "net/tests/ra8_nsc_eth.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_io", .root_source = "net/tests/ra8_nsc_io.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_lpm", .root_source = "net/tests/ra8_nsc_lpm.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_ota", .root_source = "net/tests/ra8_nsc_ota.zig" },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_periph_init_cov",
        .root_source = "net/tests/ra8_nsc_periph_init_cov.zig",
    },
    .{ .suite = "net", .name = "test_ra8_nsc_wdt", .root_source = "net/tests/ra8_nsc_wdt.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_xspi", .root_source = "net/tests/ra8_nsc_xspi.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac", .root_source = "net/tests/ra8_rmac.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac_mdio", .root_source = "net/tests/ra8_rmac_mdio.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac_mgmt_cov", .root_source = "net/tests/ra8_rmac_mgmt_cov.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac_phy", .root_source = "net/tests/ra8_rmac_phy.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac_phy_cov", .root_source = "net/tests/ra8_rmac_phy_cov.zig" },
    .{ .suite = "net", .name = "test_ra8_tsn", .root_source = "net/tests/ra8_tsn.zig" },
    .{ .suite = "wireless", .name = "test_ra8_tls", .root_source = "wireless/tests/ra8_tls.zig" },
    .{ .suite = "wireless", .name = "test_ra8_tls_net", .root_source = "wireless/tests/ra8_tls_net.zig" },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_c6link_wire",
        .root_source = "wireless/tests/ra8_c6link_wire.zig",
        .needs_c6link = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_c6link",
        .root_source = "wireless/tests/ra8_c6link.zig",
        .needs_c6link = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_ble_c6link",
        .root_source = "wireless/tests/ra8_ble_c6link.zig",
        .needs_c6link = true,
        .needs_ble = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_app_c6_ble_hci",
        .root_source = "wireless/tests/app_c6_ble_hci.zig",
        .zig_imports = &.{.{
            .name = "c6_ble_core",
            .path = "../examples/ek_ra8d2/c6_ble_hci/src/c6_ble_core.zig",
        }},
        .needs_c6link = true,
        .needs_ble = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_app_c6_ble_nimble",
        .root_source = "wireless/tests/app_c6_ble_nimble.zig",
        .zig_imports = &.{.{
            .name = "c6_ble_nimble_core",
            .path = "../examples/ek_ra8d2/c6_ble_nimble/src/c6_ble_nimble_core.zig",
        }},
        .needs_c6link = true,
        .needs_ble = true,
        .needs_nimble = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "wifi",
        .name = "test_ra8_wifi_c6link",
        .root_source = "wireless/tests/ra8_wifi_c6link.zig",
        .needs_c6link = true,
    },
};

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

    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const ra8_net_pal_mod = workspace.dependency(b, "ra8_net_pal", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_net_pal");
    const fw_secure_app_mod = workspace.dependency(b, "fw_secure_app", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_secure_app");
    const fw_tls_mod = workspace.dependency(b, "fw_tls", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_tls");
    const fw_c6link_mod = workspace.dependency(b, "fw_c6link", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_c6link");
    const fw_wifi_mod = workspace.dependency(b, "fw_wifi", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_wifi");
    const ra8_ble_host_mod = ctx.bundle.zig_archives.ra8_ble_host_dep.module("ra8_ble_host");
    const net_prov_mod = workspace.dependency(b, "ra8_net_provision", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("network_provision");
    const ra8_nsc_mod = workspace.dependency(b, "ra8_nsc", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_nsc");
    var count: usize = 0;

    for (specs) |spec| {
        const suites: []const []const u8 = if (spec.extra_suite) |es| &.{ spec.suite, es } else &.{spec.suite};
        if (!special.matchesAnySuite(ctx, spec.name, suites)) continue;
        const test_mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("ra8_regs", ra8_regs_mod);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);
        test_mod.addImport("ra8_net_pal", ra8_net_pal_mod);
        test_mod.addImport("fw_secure_app", fw_secure_app_mod);
        test_mod.addImport("fw_tls", fw_tls_mod);
        test_mod.addImport("fw_c6link", fw_c6link_mod);
        test_mod.addImport("fw_wifi", fw_wifi_mod);
        test_mod.addImport("ra8_ble_host", ra8_ble_host_mod);
        test_mod.addImport("network_provision", net_prov_mod);
        test_mod.addImport("ra8_nsc", ra8_nsc_mod);
        test_mod.addImport("ra8_c6proto", ctx.bundle.c6proto.module("ra8_c6proto"));
        test_mod.addImport("ra8_c6_model", ctx.bundle.c6_model_mod);
        test_mod.addImport("ra8_c6link_model", ctx.bundle.c6link_model_mod);
        for (spec.zig_imports) |imp| {
            const zig_mod = b.createModule(.{
                .root_source_file = repo.path(b, imp.path),
                .target = ctx.target,
                .optimize = ctx.host_optimize,
                .link_libc = true,
            });
            ctx.bundle.zig_archives.addHostFirmwareImports(zig_mod);
            zig_mod.addImport("fw_c6link", fw_c6link_mod);
            zig_mod.addImport("fw_wifi", fw_wifi_mod);
            zig_mod.addImport("ra8_ble_host", ra8_ble_host_mod);
            zig_mod.addImport("ra8_c6proto", ctx.bundle.c6proto.module("ra8_c6proto"));
            test_mod.addImport(imp.name, zig_mod);
        }

        const exe = b.addTest(.{ .name = spec.name, .root_module = test_mod, .use_llvm = true, .use_lld = true });
        if (spec.needs_c6link) {
            exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_nimble_c6link);
        }
        if (spec.needs_nimble) {
            exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_ble_host_dep.artifact("ra8_ble_host_runtime"));
            exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_ble_host_dep.artifact("ra8_nimble_host_port"));
        }
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, if (spec.extra_suite) |es| es else spec.suite, spec.name);
        count += 1;
    }
    return count;
}
