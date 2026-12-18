// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `net` and `wireless` test suites ported from C (`RA8FW-1572`).

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const mocks_support = @import("mocks_support.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    suite: []const u8,
    extra_suite: ?[]const u8 = null,
    name: []const u8,
    root_source: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    extra_c_sources: []const []const u8 = &.{},
    zig_imports: []const struct { name: []const u8, path: []const u8 } = &.{},
    needs_c6link: bool = false,
    needs_ble: bool = false,
    needs_nimble: bool = false,
    wrap_symbols: []const []const u8 = &.{},
};

const nsc_wrap_symbols = [_][]const u8{ "ra8_pwr_init", "ra8_isr_init", "ra8_dma_init" };

const specs = [_]SuiteSpec{
    .{ .suite = "net", .name = "test_ra8_layer3_switch", .root_source = "net/tests/ra8_layer3_switch_test.zig" },
    .{
        .suite = "net",
        .name = "test_ra8_net_provision",
        .root_source = "net/tests/ra8_net_provision_test.zig",
        .extra_include_dirs = &.{"../examples/ek_ra8d2/common/network_provision/inc"},
    },
    .{ .suite = "net", .name = "test_ra8_nsc", .root_source = "net/tests/ra8_nsc_test.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_comms", .root_source = "net/tests/ra8_nsc_comms_test.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_drw", .root_source = "net/tests/ra8_nsc_drw_test.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_dualcore", .root_source = "net/tests/ra8_nsc_dualcore_test.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_eth", .root_source = "net/tests/ra8_nsc_eth_test.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_io", .root_source = "net/tests/ra8_nsc_io_test.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_lpm", .root_source = "net/tests/ra8_nsc_lpm_test.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_ota", .root_source = "net/tests/ra8_nsc_ota_test.zig" },
    .{
        .suite = "net",
        .name = "test_ra8_nsc_periph_init_cov",
        .root_source = "net/tests/ra8_nsc_periph_init_cov_test.zig",
        .wrap_symbols = &nsc_wrap_symbols,
    },
    .{ .suite = "net", .name = "test_ra8_nsc_wdt", .root_source = "net/tests/ra8_nsc_wdt_test.zig" },
    .{ .suite = "net", .name = "test_ra8_nsc_xspi", .root_source = "net/tests/ra8_nsc_xspi_test.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac", .root_source = "net/tests/ra8_rmac_test.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac_mdio", .root_source = "net/tests/ra8_rmac_mdio_test.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac_mgmt_cov", .root_source = "net/tests/ra8_rmac_mgmt_cov_test.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac_phy", .root_source = "net/tests/ra8_rmac_phy_test.zig" },
    .{ .suite = "net", .name = "test_ra8_rmac_phy_cov", .root_source = "net/tests/ra8_rmac_phy_cov_test.zig" },
    .{ .suite = "net", .name = "test_ra8_tsn", .root_source = "net/tests/ra8_tsn_test.zig" },
    .{ .suite = "wireless", .name = "test_ra8_tls", .root_source = "wireless/tests/ra8_tls_test.zig" },
    .{ .suite = "wireless", .name = "test_ra8_tls_net", .root_source = "wireless/tests/ra8_tls_net_test.zig" },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_c6link_wire",
        .root_source = "wireless/tests/ra8_c6link_wire_test.zig",
        .needs_c6link = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_c6link",
        .root_source = "wireless/tests/ra8_c6link_test.zig",
        .extra_include_dirs = &.{"wireless/inc"},
        .needs_c6link = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_ra8_ble_c6link",
        .root_source = "wireless/tests/ra8_ble_c6link_test.zig",
        .needs_c6link = true,
        .needs_ble = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_app_c6_ble_hci",
        .root_source = "wireless/tests/app_c6_ble_hci_test.zig",
        .zig_imports = &.{.{
            .name = "c6_ble_core",
            .path = "../examples/ek_ra8d2/hw_validated/c6/c6_ble_hci/src/c6_ble_core.zig",
        }},
        .needs_c6link = true,
        .needs_ble = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "c6link",
        .name = "test_app_c6_ble_nimble",
        .root_source = "wireless/tests/app_c6_ble_nimble_test.zig",
        .extra_include_dirs = &.{"wireless/inc/nimble_host"},
        .zig_imports = &.{.{
            .name = "c6_ble_nimble_core",
            .path = "../examples/ek_ra8d2/hw_validated/c6/c6_ble_nimble/src/c6_ble_nimble_core.zig",
        }},
        .needs_c6link = true,
        .needs_ble = true,
        .needs_nimble = true,
    },
    .{
        .suite = "wireless",
        .extra_suite = "wifi",
        .name = "test_ra8_wifi_c6link",
        .root_source = "wireless/tests/ra8_wifi_c6link_test.zig",
        .extra_include_dirs = &.{
            "../libs/fw_wifi/inc",
            "../libs/fw_wifi/src",
        },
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

    const soc_ra8_mod = b.dependency("soc_ra8", .{}).module("soc_ra8");
    const host_common_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/host_common_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    host_common_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_common_mod.addImport("soc_ra8", soc_ra8_mod);

    const net_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/net_test_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    net_compat_mod.addImport("host_common_compat", host_common_mod);
    net_compat_mod.addImport("soc_ra8", soc_ra8_mod);

    const wireless_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/wireless_test_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    wireless_compat_mod.addImport("host_common_compat", host_common_mod);
    wireless_compat_mod.addImport("ra8_c6proto", ctx.bundle.c6proto.module("ra8_c6proto"));

    const c6_model_api_mod = mocks_support.c6ModelApiModule(b, ctx.target, ctx.c_optimize);
    var count: usize = 0;

    for (specs, 0..) |spec, idx| {
        const suites: []const []const u8 = if (spec.extra_suite) |es| &.{ spec.suite, es } else &.{spec.suite};
        if (!special.matchesAnySuite(ctx, spec.name, suites)) continue;
        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("net_test_compat", net_compat_mod);
        test_mod.addImport("wireless_test_compat", wireless_compat_mod);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);
        test_mod.addImport("c6_model_api", c6_model_api_mod);
        for (spec.zig_imports) |imp| {
            const zmod = b.createModule(.{
                .root_source_file = b.path(imp.path),
                .target = ctx.target,
                .optimize = ctx.c_optimize,
                .link_libc = true,
            });
            test_mod.addImport(imp.name, zmod);
        }

        for (spec.extra_include_dirs) |dir| test_mod.addIncludePath(b.path(dir));
        paths.addCommonIncludes(b, test_mod, ctx.bundle.c6proto);
        if (spec.needs_c6link) {
            test_mod.addIncludePath(b.path("../libs/fw_c6link/inc"));
            test_mod.addIncludePath(b.path("../libs/fw_c6link/src"));
            const c6_c = fs_glob.globBySuffix(b, "../libs/fw_c6link/src", ".c", false, &.{});
            if (c6_c.len > 0) {
                test_mod.addCSourceFiles(.{ .root = b.path("../libs/fw_c6link/src"), .files = c6_c, .flags = &paths.special_test_c_flags });
            }
        }
        if (spec.needs_ble) {
            paths.addBleIncludes(test_mod, ctx.bundle.zig_archives.ra8_ble_host_dep);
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
            test_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
            test_mod.addImport("ra8_hal", ctx.bundle.zig_archives.ra8_hal_mod);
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
            if (ctx.bundle.lib) |lib| link_cmd.addArtifactArg(lib);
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
                exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_ble_host_dep.artifact("ra8_ble_host_compat"));
                exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_ble_host_dep.artifact("ra8_nimble_host_port"));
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
