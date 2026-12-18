// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_epaper_waits.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");
const ra8_io = @import("ra8_io");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_epaper_wait_cmd_second: u32 = 1;
const k_epaper_wait_data_first: u32 = 2;
const k_epaper_wait_data_second: u32 = 3;
const k_epaper_wait_read_first: u32 = 4;
const k_epaper_wait_read_second: u32 = 5;

const k_epaper_test_pclka_hz: u32 = 100000000;
const k_epaper_test_baud_hz: u32 = 12000000;
const k_epaper_test_panel_w: u16 = 800;
const k_epaper_test_panel_h: u16 = 600;
const k_epaper_test_vcom_loopback: u16 = 0xFFFF;

var s_bus: c.ra8_io_spi_bus_t = std.mem.zeroes(c.ra8_io_spi_bus_t);
var s_bus_ops: c.ra8_spi_bus_ops_t = std.mem.zeroes(c.ra8_spi_bus_ops_t);

fn pinPort(pin: soc.common.ra8_port_pin_t) soc.common.ra8_port_t {
    return @intCast((pin >> 8) & 0xFF);
}

fn makeCfg() hal.epaper.Cfg {
    return .{
        .bus = .{ .xfer8 = @ptrCast(s_bus_ops.xfer8), .ctx = s_bus_ops.ctx },
        .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
        .reset_pin = 0,
        .busy_pin = 0,
        .panel_width = k_epaper_test_panel_w,
        .panel_height = k_epaper_test_panel_h,
    };
}

fn prep() !void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = hal.epaper.ra8_epaper_sleep();
    _ = c.ra8_mstp_init();

    const spi_cfg: c.ra8_spi_cfg_t = .{
        .baud_hz = k_epaper_test_baud_hz,
        .pclka_hz = k_epaper_test_pclka_hz,
        .mode = c.k_ra8_spi_mode_0,
        .lsb_first = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&s_bus), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_spi_bus_as_ops(&s_bus, &s_bus_ops));
}

fn stageSpsrReady() void {
    const both: u32 = @as(u32, soc.spi.k_ra8_spsr_mask_sptef) | @as(u32, soc.spi.k_ra8_spsr_mask_sprf);
    for (0..2) |ch| {
        const reg = soc.spi.ra8_spi(@intCast(ch));
        if (reg != null) {
            reg.?.SPSR = both;
        }
    }
}

fn hrdyKey(cfg: *const hal.epaper.Cfg) *const volatile anyopaque {
    return @ptrCast(&soc.port.ra8_port(pinPort(cfg.busy_pin)).?.PCNTR2);
}

test "epaper write_cmd: second HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), k_epaper_wait_cmd_second));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.epaper.ra8_epaper_sleep());

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper write_data16: first HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), k_epaper_wait_data_first));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.epaper.ra8_epaper_set_vcom(k_epaper_test_vcom_loopback));
    try std.testing.expect(!hal.epaper.ra8_epaper_vcom_verified());

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_set_vcom(k_epaper_test_vcom_loopback));
    try std.testing.expect(hal.epaper.ra8_epaper_vcom_verified());
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper write_data16: second HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), k_epaper_wait_data_second));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.epaper.ra8_epaper_set_vcom(k_epaper_test_vcom_loopback));
    try std.testing.expect(!hal.epaper.ra8_epaper_vcom_verified());

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_set_vcom(k_epaper_test_vcom_loopback));
    try std.testing.expect(hal.epaper.ra8_epaper_vcom_verified());
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper read_data16: first HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    var mv: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), k_epaper_wait_read_first));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(@as(u16, 0), mv);

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper read_data16: second HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));

    var mv: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), k_epaper_wait_read_second));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(@as(u16, 0), mv);

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}

test "epaper init: post-reset HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(hrdyKey(&cfg)));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.epaper.ra8_epaper_init(&cfg));
    try std.testing.expect(!hal.epaper.ra8_epaper_vcom_verified());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.epaper.ra8_epaper_sleep());

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.epaper.ra8_epaper_sleep());
}
