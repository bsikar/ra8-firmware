// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `usb` test suites.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    name: []const u8,
    root_source: []const u8,
    zig_imports: []const struct { name: []const u8, path: []const u8 } = &.{},
};

const specs = [_]SuiteSpec{
    .{ .name = "test_ra8_dfu_signed", .root_source = "usb/tests/ra8_dfu_signed.zig" },
    .{ .name = "test_ra8_usb", .root_source = "usb/tests/ra8_usb.zig" },
    .{ .name = "test_ra8_usb_cdc", .root_source = "usb/tests/ra8_usb_cdc.zig" },
    .{ .name = "test_ra8_usb_cdc_cov", .root_source = "usb/tests/ra8_usb_cdc_cov.zig" },
    .{ .name = "test_ra8_usb_composite", .root_source = "usb/tests/ra8_usb_composite.zig" },
    .{ .name = "test_ra8_usb_device_cov", .root_source = "usb/tests/ra8_usb_device_cov.zig" },
    .{ .name = "test_ra8_usb_haud", .root_source = "usb/tests/ra8_usb_haud.zig" },
    .{ .name = "test_ra8_usb_hhid", .root_source = "usb/tests/ra8_usb_hhid.zig" },
    .{ .name = "test_ra8_usb_hhub", .root_source = "usb/tests/ra8_usb_hhub.zig" },
    .{ .name = "test_ra8_usb_hmsc", .root_source = "usb/tests/ra8_usb_hmsc.zig" },
    .{ .name = "test_ra8_usb_hmsc_cov", .root_source = "usb/tests/ra8_usb_hmsc_cov.zig" },
    .{ .name = "test_ra8_usb_host_bulk_cov", .root_source = "usb/tests/ra8_usb_host_bulk_cov.zig" },
    .{ .name = "test_ra8_usb_host_ctrl_cov", .root_source = "usb/tests/ra8_usb_host_ctrl_cov.zig" },
    .{ .name = "test_ra8_usb_mcdc", .root_source = "usb/tests/ra8_usb_mcdc.zig" },
    .{ .name = "test_ra8_usb_paud", .root_source = "usb/tests/ra8_usb_paud.zig" },
    .{ .name = "test_ra8_usb_paud_cov", .root_source = "usb/tests/ra8_usb_paud_cov.zig" },
    .{ .name = "test_ra8_usb_phid", .root_source = "usb/tests/ra8_usb_phid.zig" },
    .{ .name = "test_ra8_usb_pmsc", .root_source = "usb/tests/ra8_usb_pmsc.zig" },
    .{ .name = "test_ra8_usb_pmsc_guards", .root_source = "usb/tests/ra8_usb_pmsc_guards.zig" },
    .{ .name = "test_ra8_usb_pmsc_scsi_cov", .root_source = "usb/tests/ra8_usb_pmsc_scsi_cov.zig" },
    .{ .name = "test_ra8_usb_pprn", .root_source = "usb/tests/ra8_usb_pprn.zig" },
    .{ .name = "test_ra8_usb_pprn_cov", .root_source = "usb/tests/ra8_usb_pprn_cov.zig" },
    .{ .name = "test_ra8_usb_pvnd", .root_source = "usb/tests/ra8_usb_pvnd.zig" },
    .{ .name = "test_ra8_usb_pvnd_cov", .root_source = "usb/tests/ra8_usb_pvnd_cov.zig" },
    .{
        .name = "test_ra8_usb_role_flip",
        .root_source = "usb/tests/ra8_usb_role_flip.zig",
        .zig_imports = &.{.{
            .name = "usb_role_flip",
            .path = "../examples/ek_ra8d2/usb_role_flip/src/usb_role_flip_steps.zig",
        }},
    },
    .{ .name = "test_ra8_usb_xfer_cov", .root_source = "usb/tests/ra8_usb_xfer_cov.zig" },
    .{ .name = "test_ux_dcd_ra8_usb", .root_source = "usb/tests/ux_dcd_ra8_usb.zig" },
    .{ .name = "test_ux_hcd_ra8_usb", .root_source = "usb/tests/ux_hcd_ra8_usb.zig" },
};

pub fn wireUsbSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx, spec.name, &.{"usb"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const host_hal_mocks_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    host_hal_mocks_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_hal_mocks_mod.addImport("ra8_regs", ra8_regs_mod);

    const usb_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/usb_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    usb_api_mod.addImport("host_common_api", host_hal_mocks_mod);
    usb_api_mod.addImport("ra8_hal", ctx.bundle.zig_archives.ra8_hal_mod);
    usb_api_mod.addImport("ra8_regs", ra8_regs_mod);
    usb_api_mod.addImport("ra8_usb_pal", ctx.bundle.zig_archives.ra8_usb_pal_mod);
    usb_api_mod.addImport("fw_crypto", workspace.dependency(b, "fw_crypto", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_crypto"));
    usb_api_mod.addImport("ra8_dfu", workspace.dependency(b, "ra8_dfu", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_dfu"));
    usb_api_mod.addImport("ra8_rot", workspace.dependency(b, "ra8_rot", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_rot"));

    const hal_ext_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/ra8_hal_ext.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });

    var count: usize = 0;
    for (specs) |spec| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{"usb"})) continue;

        const test_mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("usb_api", usb_api_mod);
        test_mod.addImport("ra8_regs", ra8_regs_mod);
        test_mod.addImport("ra8_hal_ext", hal_ext_mod);
        for (spec.zig_imports) |imp| {
            const zig_mod = b.createModule(.{
                .root_source_file = repo.path(b, imp.path),
                .target = ctx.target,
                .optimize = ctx.host_optimize,
                .link_libc = true,
                .sanitize_c = .off,
            });
            zig_mod.addImport("usb_api", usb_api_mod);
            ctx.bundle.zig_archives.addHostFirmwareImports(zig_mod);
            if (std.mem.eql(u8, imp.name, "usb_role_flip")) {
                const dcd_wf = b.addWriteFiles();
                const dcd_shim = dcd_wf.add("ux_dcd_ra8_usb_mock_shim.zig",
                    \\pub extern fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) u16;
                    \\pub extern fn ux_dcd_ra8_usb_uninitialize() callconv(.c) u16;
                    \\
                );
                zig_mod.addImport("ux_dcd_ra8_usb", b.createModule(.{
                    .root_source_file = dcd_shim,
                    .target = ctx.target,
                    .optimize = ctx.host_optimize,
                }));
            }
            test_mod.addImport(imp.name, zig_mod);
        }

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "usb", spec.name);
        count += 1;
    }
    return count;
}
