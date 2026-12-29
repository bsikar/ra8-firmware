// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig mock and app-integration test suites.

const std = @import("std");
const workspace = @import("../../build/workspace/all.zig");
const repo = @import("repo.zig");
const mocks_tests_part2 = @import("mocks_tests_part2.zig");
const special_tests = @import("special_tests.zig");

pub const ZigImportSpec = struct {
    name: []const u8,
    root_source: []const u8,
};

pub const MockTestSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8 = "",
    zig_imports: []const ZigImportSpec = &.{},
    suites: []const []const u8 = &.{"mocks"},
};

const specs_part1 = [_]MockTestSpec{
    .{
        .name = "test_app_acmphs_compare",
        .root_source = "mocks/tests/app_acmphs_compare.zig",
    },
    .{
        .name = "test_app_adc_b_demo",
        .root_source = "mocks/tests/app_adc_b_demo.zig",
    },
    .{
        .name = "test_app_agt_periodic",
        .root_source = "mocks/tests/app_agt_periodic.zig",
    },
    .{
        .name = "test_app_bkup_survival_demo",
        .root_source = "mocks/tests/app_bkup_survival_demo.zig",
    },
    .{
        .name = "test_app_blink_hal",
        .root_source = "mocks/tests/app_blink_hal.zig",
    },
    .{
        .name = "test_app_blink_m33_hal",
        .root_source = "mocks/tests/app_blink_m33_hal.zig",
        .zig_imports = &.{.{
            .name = "blink_m33_hal",
            .root_source = "../examples/ek_ra8d2/blink_m33_hal/src/blink_m33_hal_step.zig",
        }},
    },
    .{
        .name = "test_app_cac_accuracy_demo",
        .root_source = "mocks/tests/app_cac_accuracy_demo.zig",
    },
    .{
        .name = "test_app_cache_hal_enable_demo",
        .root_source = "mocks/tests/app_cache_hal_enable_demo.zig",
    },
    .{
        .name = "test_app_can_classic_loopback",
        .root_source = "mocks/tests/app_can_classic_loopback.zig",
    },
    .{
        .name = "test_app_canfd_filter_demo",
        .root_source = "mocks/tests/app_canfd_filter_demo.zig",
    },
    .{
        .name = "test_app_canfd_loopback",
        .root_source = "mocks/tests/app_canfd_loopback.zig",
    },
    .{
        .name = "test_app_clock_check",
        .root_source = "mocks/tests/app_clock_check.zig",
    },
    .{
        .name = "test_app_cpu1_pingpong",
        .root_source = "mocks/tests/app_cpu1_pingpong.zig",
    },
    .{
        .name = "test_app_crc_demo",
        .root_source = "mocks/tests/app_crc_demo.zig",
    },
    .{
        .name = "test_app_crypto_aes_demo",
        .root_source = "mocks/tests/app_crypto_aes_demo.zig",
    },
    .{
        .name = "test_app_dac_b_demo",
        .root_source = "mocks/tests/app_dac_b_demo.zig",
    },
    .{
        .name = "test_app_dac_waveform",
        .root_source = "mocks/tests/app_dac_waveform.zig",
    },
    .{
        .name = "test_app_display_pal_animation",
        .root_source = "mocks/tests/app_display_pal_animation.zig",
    },
    .{
        .name = "test_app_dma_memcopy_demo",
        .root_source = "mocks/tests/app_dma_memcopy_demo.zig",
    },
    .{
        .name = "test_app_dma_memcopy_hal",
        .root_source = "mocks/tests/app_dma_memcopy_hal.zig",
    },
    .{
        .name = "test_app_doc_demo",
        .root_source = "mocks/tests/app_doc_demo.zig",
    },
    .{
        .name = "test_app_dotf_selftest_demo",
        .root_source = "mocks/tests/app_dotf_selftest_demo.zig",
    },
    .{
        .name = "test_app_drw_fill_demo",
        .root_source = "mocks/tests/app_drw_fill_demo.zig",
    },
    .{
        .name = "test_app_dtc_isr_arm_demo",
        .root_source = "mocks/tests/app_dtc_isr_arm_demo.zig",
    },
    .{
        .name = "test_app_dtc_transfer_demo",
        .root_source = "mocks/tests/app_dtc_transfer_demo.zig",
    },
    .{
        .name = "test_app_ecc_monitor_demo",
        .root_source = "mocks/tests/app_ecc_monitor_demo.zig",
    },
    .{
        .name = "test_app_elc_event_demo",
        .root_source = "mocks/tests/app_elc_event_demo.zig",
    },
    .{
        .name = "test_app_epaper_refresh",
        .root_source = "mocks/tests/app_epaper_refresh.zig",
    },
    .{
        .name = "test_app_eth_hal_bringup",
        .root_source = "mocks/tests/app_eth_hal_bringup.zig",
    },
    .{
        .name = "test_app_eth_loopback",
        .root_source = "mocks/tests/app_eth_loopback.zig",
    },
    .{
        .name = "test_app_flash_journal",
        .root_source = "mocks/tests/app_flash_journal.zig",
    },
    .{
        .name = "test_app_gpio_input_demo",
        .root_source = "mocks/tests/app_gpio_input_demo.zig",
    },
    .{
        .name = "test_app_gpt_capture_input",
        .root_source = "mocks/tests/app_gpt_capture_input.zig",
    },
    .{
        .name = "test_app_gpt_edge_capture_count",
        .root_source = "mocks/tests/app_gpt_edge_capture_count.zig",
    },
    .{
        .name = "test_app_gpt_pwm_demo",
        .root_source = "mocks/tests/app_gpt_pwm_demo.zig",
    },
    .{
        .name = "test_app_hal_timebase_demo",
        .root_source = "mocks/tests/app_hal_timebase_demo.zig",
    },
    .{
        .name = "test_app_i2c_i3c_combined",
        .root_source = "mocks/tests/app_i2c_i3c_combined.zig",
    },
    .{
        .name = "test_app_i2c_loopback",
        .root_source = "mocks/tests/app_i2c_loopback.zig",
    },
    .{
        .name = "test_app_i3c_i2c_peripheral_demo",
        .root_source = "mocks/tests/app_i3c_i2c_peripheral_demo.zig",
    },
    .{
        .name = "test_app_i3c_loopback",
        .root_source = "mocks/tests/app_i3c_loopback.zig",
    },
    .{
        .name = "test_app_icu_extint_demo",
        .root_source = "mocks/tests/app_icu_extint_demo.zig",
    },
    .{
        .name = "test_app_iic_b_facade_demo",
        .root_source = "mocks/tests/app_iic_b_facade_demo.zig",
    },
    .{
        .name = "test_app_iwdt_demo",
        .root_source = "mocks/tests/app_iwdt_demo.zig",
    },
    .{
        .name = "test_app_kint_demo",
        .root_source = "mocks/tests/app_kint_demo.zig",
    },
    .{
        .name = "test_app_lcd_demo",
        .root_source = "mocks/tests/app_lcd_demo.zig",
    },
    .{
        .name = "test_app_lpm_deep_sleep_demo",
        .root_source = "mocks/tests/app_lpm_deep_sleep_demo.zig",
    },
    .{
        .name = "test_app_lpm_deep_standby_1_demo",
        .root_source = "mocks/tests/app_lpm_deep_standby_1_demo.zig",
    },
    .{
        .name = "test_app_lpm_deep_standby_2_demo",
        .root_source = "mocks/tests/app_lpm_deep_standby_2_demo.zig",
    },
};

pub fn wireMocksSuites(b: *std.Build, ctx: special_tests.SpecialContext) usize {
    var wanted_any = false;
    const all_specs = specs_part1 ++ mocks_tests_part2.specs;
    for (all_specs) |spec| {
        if (special_tests.matchesAnySuite(ctx, spec.name, spec.suites)) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const fw_crypto_mod = workspace.dependency(b, "fw_crypto", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_crypto");
    const ra8_display_pal_mod = workspace.dependency(b, "ra8_display_pal", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_display_pal");
    const fw_power_profile_mod = workspace.dependency(b, "fw_power_profile", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_power_profile");
    const fw_touch_cal_mod = workspace.dependency(b, "fw_touch_cal", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_touch_cal");
    const fw_modem_at_mod = workspace.dependency(b, "fw_modem_at", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_modem_at");
    const fw_wifi_mod = workspace.dependency(b, "fw_wifi", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_wifi");
    const ra8_mpu_mod = workspace.dependency(b, "ra8_mpu", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_mpu");
    const fw_arch_armv8m_mod = workspace.dependency(b, "fw_arch_armv8m", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_arch_armv8m");
    const ra8_nsc_mod = workspace.dependency(b, "ra8_nsc", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_nsc");

    var count: usize = 0;

    for (all_specs) |spec| {
        if (!special_tests.matchesAnySuite(ctx, spec.name, spec.suites)) {
            continue;
        }
        const test_mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("ra8_regs", ra8_regs_mod);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io_mod);
        test_mod.addImport("fw_crypto", fw_crypto_mod);
        test_mod.addImport("ra8_display_pal", ra8_display_pal_mod);
        test_mod.addImport("fw_power_profile", fw_power_profile_mod);
        test_mod.addImport("fw_touch_cal", fw_touch_cal_mod);
        test_mod.addImport("ra8_usb_pal", ctx.bundle.zig_archives.ra8_usb_pal_mod);
        test_mod.addImport("fw_gfx", ctx.bundle.zig_archives.fw_gfx_mod);
        test_mod.addImport("fw_widget", ctx.bundle.zig_archives.fw_widget_mod);
        test_mod.addImport("fw_box", ctx.bundle.zig_archives.fw_box_mod);
        test_mod.addImport("fw_app", ctx.bundle.zig_archives.fw_app_mod);
        test_mod.addImport("fw_ota", ctx.bundle.zig_archives.fw_ota_mod);
        test_mod.addImport("fw_modem_at", fw_modem_at_mod);
        test_mod.addImport("fw_wifi", fw_wifi_mod);
        test_mod.addImport("fw_mem", ctx.bundle.zig_archives.fw_mem_mod);
        test_mod.addImport("fw_fs", ctx.bundle.zig_archives.fw_fs_mod);
        test_mod.addImport("ra8_mpu", ra8_mpu_mod);
        test_mod.addImport("fw_arch_armv8m", fw_arch_armv8m_mod);
        test_mod.addImport("ra8_nsc", ra8_nsc_mod);

        for (spec.zig_imports) |zi| {
            const zig_mod = b.createModule(.{
                .root_source_file = repo.path(b, zi.root_source),
                .target = ctx.target,
                .optimize = ctx.host_optimize,
                .link_libc = true,
                .sanitize_c = .off,
            });
            ctx.bundle.zig_archives.addHostFirmwareImports(zig_mod);
            zig_mod.addImport("fw_wifi", workspace.dependency(b, "fw_wifi", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_wifi"));
            test_mod.addImport(zi.name, zig_mod);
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
        special_tests.recordTest(b, ctx.manifest, "mocks", spec.name);
        count += 1;
    }
    return count;
}
