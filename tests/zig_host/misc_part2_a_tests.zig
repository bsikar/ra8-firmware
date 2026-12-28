// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 2a, pure-Zig compat).

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const special = @import("special_tests.zig");

pub const MiscSpec = struct {
    name: []const u8,
    root_source: []const u8,
    is_host: bool = false,
};

const specs_a = [_]MiscSpec{
    .{ .name = "test_ra8_epaper", .root_source = "misc/tests/ra8_epaper.zig" },
    .{ .name = "test_ra8_epaper_pure", .root_source = "misc/tests/ra8_epaper_pure.zig" },
    .{ .name = "test_ra8_epaper_waits", .root_source = "misc/tests/ra8_epaper_waits.zig" },
    .{ .name = "test_ra8_err", .root_source = "misc/tests/ra8_err.zig" },
    .{ .name = "test_ra8_err_to_str", .root_source = "misc/tests/ra8_err_to_str.zig" },
    .{ .name = "test_ra8_error_handler", .root_source = "misc/tests/ra8_error_handler.zig" },
    .{ .name = "test_ra8_esp_hosted_fmt", .root_source = "misc/tests/ra8_esp_hosted_fmt.zig" },
    .{ .name = "test_ra8_esp_hosted_gpio", .root_source = "misc/tests/ra8_esp_hosted_gpio.zig" },
    .{ .name = "test_ra8_esp_hosted_log", .root_source = "misc/tests/ra8_esp_hosted_log.zig" },
    .{ .name = "test_ra8_esp_hosted_osi", .root_source = "misc/tests/ra8_esp_hosted_osi.zig" },
    .{ .name = "test_ra8_esp_hosted_pins", .root_source = "misc/tests/ra8_esp_hosted_pins.zig" },
    .{ .name = "test_ra8_esp_hosted_port", .root_source = "misc/tests/ra8_esp_hosted_port.zig" },
    .{ .name = "test_ra8_esp_hosted_rtos", .root_source = "misc/tests/ra8_esp_hosted_rtos.zig" },
    .{ .name = "test_ra8_esp_hosted_rtos_pool", .root_source = "misc/tests/ra8_esp_hosted_rtos_pool.zig" },
    .{ .name = "test_ra8_esp_hosted_spi", .root_source = "misc/tests/ra8_esp_hosted_spi.zig" },
    .{ .name = "test_ra8_eth", .root_source = "misc/tests/ra8_eth.zig" },
    .{ .name = "test_ra8_eth_coma", .root_source = "misc/tests/ra8_eth_coma.zig" },
    .{ .name = "test_ra8_eth_gptp", .root_source = "misc/tests/ra8_eth_gptp.zig" },
    .{ .name = "test_ra8_eth_gwca", .root_source = "misc/tests/ra8_eth_gwca.zig" },
    .{ .name = "test_ra8_eth_gwca_default_cov", .root_source = "misc/tests/ra8_eth_gwca_default_cov.zig" },
    .{ .name = "test_ra8_eth_gwca_queue_cov", .root_source = "misc/tests/ra8_eth_gwca_queue_cov.zig" },
    .{ .name = "test_ra8_eth_mfwd", .root_source = "misc/tests/ra8_eth_mfwd.zig" },
    .{ .name = "test_ra8_etha", .root_source = "misc/tests/ra8_etha.zig" },
    .{ .name = "test_ra8_etha_mcdc", .root_source = "misc/tests/ra8_etha_mcdc.zig" },
    .{ .name = "test_ra8_etha_ring_cfg", .root_source = "misc/tests/ra8_etha_ring_cfg.zig" },
    .{ .name = "test_ra8_etha_rmac_edge_cases", .root_source = "misc/tests/ra8_etha_rmac_edge_cases.zig" },
    .{ .name = "test_ra8_etha_stats_cov", .root_source = "misc/tests/ra8_etha_stats_cov.zig" },
    .{ .name = "test_ra8_etha_tas", .root_source = "misc/tests/ra8_etha_tas.zig" },
    .{ .name = "test_ra8_exception", .root_source = "misc/tests/ra8_exception.zig" },
    .{ .name = "test_ra8_fake_time", .root_source = "misc/tests/ra8_fake_time.zig" },
    .{ .name = "test_ra8_fake_world", .root_source = "misc/tests/ra8_fake_world.zig" },
};

pub fn wireMiscSpecs(
    b: *std.Build,
    ctx: special.SpecialContext,
    specs: []const MiscSpec,
    group_prefix: []const u8,
) usize {
    _ = group_prefix;
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx, spec.name, &.{"misc"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const fw_net_policy_mod = workspace.dependency(b, "fw_net_policy", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_net_policy");
    const fw_if_api_mod = workspace.dependency(b, "if", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_if_api");
    const fw_arch_armv8m_mod = workspace.dependency(b, "fw_arch_armv8m", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_arch_armv8m");
    const ra8_c6proto_mod = ctx.bundle.c6proto.module("ra8_c6proto");

    var count: usize = 0;
    for (specs) |spec| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{"misc"})) continue;

        const mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io_mod);
        mod.addImport("ra8_regs", ra8_regs_mod);
        mod.addImport("fw_imgdec", ctx.bundle.zig_archives.fw_imgdec_mod);
        mod.addImport("ra8_c6proto", ra8_c6proto_mod);
        mod.addImport("fw_mem", ctx.bundle.zig_archives.fw_mem_mod);
        mod.addImport("fw_net_policy", fw_net_policy_mod);
        mod.addImport("fw_if_api", fw_if_api_mod);
        mod.addImport("ra8_posix", ctx.bundle.zig_archives.ra8_posix_mod);
        mod.addImport("fw_arch_armv8m", fw_arch_armv8m_mod);

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = mod,
            .use_llvm = true,
            .use_lld = true,
        });
        if (spec.is_host) exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_posix);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "misc", spec.name);
        count += 1;
    }
    return count;
}

pub fn wireMiscPart2A(b: *std.Build, ctx: special.SpecialContext) usize {
    return wireMiscSpecs(b, ctx, &specs_a, "misc_p2a");
}
