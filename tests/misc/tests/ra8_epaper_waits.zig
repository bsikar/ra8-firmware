// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_epaper_waits`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const ra8_io = @import("ra8_io");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");

const epaper_wait_cmd_second: u32 = 1;
const epaper_wait_data_first: u32 = 2;
const epaper_wait_data_second: u32 = 3;
const epaper_wait_read_first: u32 = 4;
const epaper_wait_read_second: u32 = 5;

const epaper_test_pclka_hz: u32 = 100000000;
const epaper_test_baud_hz: u32 = 12000000;
const epaper_test_panel_w: u16 = 800;
const epaper_test_panel_h: u16 = 600;
const epaper_test_vcom_loopback: u16 = 0xFFFF;

var state_bus: ra8_io.spi_bus_mod.Bus = .{};
var bus_ops: ra8_io.spi_bus_mod.Ops = .{};

fn pinPort(pin: soc.common.Ra8PortPin) soc.common.Ra8Port {
    return @intCast((pin >> 8) & 0xFF);
}

fn makeCfg() ext_ic.epaper.Cfg {
    return .{
        .bus = .{ .xfer8 = @ptrCast(bus_ops.xfer8), .ctx = bus_ops.ctx },
        .waveform = .{ .init = 0, .du = 1, .gc16 = 2, .a2 = 4 },
        .reset_pin = 0,
        .busy_pin = 0,
        .panel_width = epaper_test_panel_w,
        .panel_height = epaper_test_panel_h,
    };
}

fn prep() !void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = ext_ic.epaper.ra8_epaper_sleep();
    _ = hal.abi.ra8_mstp_init();

    const spi_cfg: hal.spi.Cfg = .{
        .baud_hz = epaper_test_baud_hz,
        .pclka_hz = epaper_test_pclka_hz,
        .mode = 0,
        .lsb_first = false,
        .loopback = false,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_spi_init(0, &spi_cfg));
    try std.testing.expectEqual(err.ok, ra8_io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b(@ptrCast(&state_bus), 0));
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_spi_bus_as_ops(&state_bus, &bus_ops));
}

fn stageSpsrReady() void {
    const both: u32 = @as(u32, soc.spi.ra8_spsr_mask_sptef) | @as(u32, soc.spi.ra8_spsr_mask_sprf);
    for (0..2) |ch| {
        const reg = soc.spi.ra8_spi(@intCast(ch));
        if (reg != null) {
            reg.?.SPSR = both;
        }
    }
}

fn hrdyKey(cfg: *const ext_ic.epaper.Cfg) *const volatile anyopaque {
    return @ptrCast(&soc.port.ra8_port(pinPort(cfg.busy_pin)).?.PCNTR2);
}

test "epaper write_cmd: second HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), epaper_wait_cmd_second));
    try std.testing.expectEqual(err.hw_timeout, ext_ic.epaper.ra8_epaper_sleep());

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper write_data16: first HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), epaper_wait_data_first));
    try std.testing.expectEqual(err.hw_timeout, ext_ic.epaper.ra8_epaper_set_vcom(epaper_test_vcom_loopback));
    try std.testing.expect(!ext_ic.epaper.ra8_epaper_vcom_verified());

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_set_vcom(epaper_test_vcom_loopback));
    try std.testing.expect(ext_ic.epaper.ra8_epaper_vcom_verified());
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper write_data16: second HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), epaper_wait_data_second));
    try std.testing.expectEqual(err.hw_timeout, ext_ic.epaper.ra8_epaper_set_vcom(epaper_test_vcom_loopback));
    try std.testing.expect(!ext_ic.epaper.ra8_epaper_vcom_verified());

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_set_vcom(epaper_test_vcom_loopback));
    try std.testing.expect(ext_ic.epaper.ra8_epaper_vcom_verified());
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper read_data16: first HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    var mv: u16 = 0;
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), epaper_wait_read_first));
    try std.testing.expectEqual(err.hw_timeout, ext_ic.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(@as(u16, 0), mv);

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper read_data16: second HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));

    var mv: u16 = 0;
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_nth_wait(hrdyKey(&cfg), epaper_wait_read_second));
    try std.testing.expectEqual(err.hw_timeout, ext_ic.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(@as(u16, 0), mv);

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_get_vcom(&mv));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}

test "epaper init: post-reset HRDY wait timeout re-raises" {
    try prep();
    stageSpsrReady();
    const cfg = makeCfg();

    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(hrdyKey(&cfg)));
    try std.testing.expectEqual(err.hw_timeout, ext_ic.epaper.ra8_epaper_init(&cfg));
    try std.testing.expect(!ext_ic.epaper.ra8_epaper_vcom_verified());
    try std.testing.expectEqual(err.invalid_state, ext_ic.epaper.ra8_epaper_sleep());

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_init(&cfg));
    try std.testing.expectEqual(err.ok, ext_ic.epaper.ra8_epaper_sleep());
}
