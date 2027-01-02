//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Vectors for the RA8 chip adapter behind the neutral clock port.

const std = @import("std");
const err_mod = @import("fw_core").err;
const fw_clock = @import("fw_if_api").clock;
const if_ra8_cgc = @import("if_ra8_cgc");

const ra8_clock_id_pclka: u8 = 3;
const fw_clock_module_none: u8 = 0;
const fw_clock_module_core: u8 = 1;
const fw_clock_module_uart: u8 = 2;
const fw_clock_module_spi: u8 = 3;
const fw_clock_module_i2c: u8 = 4;
const fw_clock_module_can: u8 = 5;
const fw_clock_module_timer: u8 = 6;
const fw_clock_module_pwm: u8 = 7;
const fw_clock_module_adc: u8 = 8;
const fw_clock_module_dac: u8 = 9;
const fw_clock_module_dma: u8 = 10;
const fw_clock_module_display: u8 = 11;
const fw_clock_module_camera: u8 = 12;
const fw_clock_module_usb: u8 = 13;
const fw_clock_module_ethernet: u8 = 14;
const fw_clock_module_sdhost: u8 = 15;
const fw_clock_module_crypto: u8 = 16;
const fw_clock_module_rtc: u8 = 17;
const fw_clock_module_watchdog: u8 = 18;
const fw_clock_module_memory: u8 = 19;
const soc = @import("ra8_regs");

const resolvable = [_]u8{
    fw_clock_module_core,
    fw_clock_module_uart,
    fw_clock_module_spi,
    fw_clock_module_i2c,
    fw_clock_module_can,
    fw_clock_module_adc,
    fw_clock_module_dac,
    fw_clock_module_dma,
    fw_clock_module_display,
    fw_clock_module_camera,
    fw_clock_module_ethernet,
    fw_clock_module_sdhost,
    fw_clock_module_crypto,
    fw_clock_module_memory,
};

const absent = [_]u8{
    fw_clock_module_none,
    fw_clock_module_timer,
    fw_clock_module_pwm,
    fw_clock_module_usb,
    fw_clock_module_rtc,
    fw_clock_module_watchdog,
};

test "every row this adapter claims resolves at index 0" {
    for (resolvable) |kind| {
        const module: fw_clock.Module = .{ .kind = kind, .index = 0 };
        var row: if_ra8_cgc.Row = .{};
        try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(module, &row));
        try std.testing.expect(row.has_domain or row.has_gate);
    }
}

test "kinds with no row report not_found, not a zeroed row" {
    for (absent) |kind| {
        const module: fw_clock.Module = .{ .kind = kind, .index = 0 };
        var row: if_ra8_cgc.Row = .{};
        try std.testing.expectEqual(err_mod.not_found, if_ra8_cgc.abi.fw_clock_ra8_resolve(module, &row));
        try std.testing.expect(!row.has_domain);
        try std.testing.expect(!row.has_gate);
    }
}

test "uart 0..9 walk SCI0 down to SCI9" {
    const want = [_]soc.mstp.Ra8Mstp{
        soc.mstp.ra8_mstp_sci0, soc.mstp.ra8_mstp_sci1, soc.mstp.ra8_mstp_sci2, soc.mstp.ra8_mstp_sci3, soc.mstp.ra8_mstp_sci4,
        soc.mstp.ra8_mstp_sci5, soc.mstp.ra8_mstp_sci6, soc.mstp.ra8_mstp_sci7, soc.mstp.ra8_mstp_sci8, soc.mstp.ra8_mstp_sci9,
    };

    for (want, 0..) |expected_gate, i| {
        const module: fw_clock.Module = .{
            .kind = fw_clock_module_uart,
            .index = @intCast(i),
        };
        var row: if_ra8_cgc.Row = .{};
        try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(module, &row));
        try std.testing.expectEqual(expected_gate, row.gate);
        try std.testing.expectEqual(ra8_clock_id_pclka, row.domain);
    }
}

test "i2c, spi, can, sdhost and dac runs match the MSTP table" {
    const i2c2: fw_clock.Module = .{ .kind = fw_clock_module_i2c, .index = 2 };
    const spi1: fw_clock.Module = .{ .kind = fw_clock_module_spi, .index = 1 };
    const can1: fw_clock.Module = .{ .kind = fw_clock_module_can, .index = 1 };
    const sd1: fw_clock.Module = .{ .kind = fw_clock_module_sdhost, .index = 1 };
    const dac1: fw_clock.Module = .{ .kind = fw_clock_module_dac, .index = 1 };
    var row: if_ra8_cgc.Row = .{};

    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(i2c2, &row));
    try std.testing.expectEqual(soc.mstp.ra8_mstp_iic2, row.gate);
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(spi1, &row));
    try std.testing.expectEqual(soc.mstp.ra8_mstp_spi1, row.gate);
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(can1, &row));
    try std.testing.expectEqual(soc.mstp.ra8_mstp_canfd1, row.gate);
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(sd1, &row));
    try std.testing.expectEqual(soc.mstp.ra8_mstp_sdhi1, row.gate);
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(dac1, &row));
    try std.testing.expectEqual(soc.mstp.ra8_mstp_dac12_1, row.gate);
}

test "one past the last instance of a run is not_found" {
    const uart10: fw_clock.Module = .{ .kind = fw_clock_module_uart, .index = 10 };
    const i2c3: fw_clock.Module = .{ .kind = fw_clock_module_i2c, .index = 3 };
    const core1: fw_clock.Module = .{ .kind = fw_clock_module_core, .index = 1 };
    var row: if_ra8_cgc.Row = .{};

    try std.testing.expectEqual(err_mod.not_found, if_ra8_cgc.abi.fw_clock_ra8_resolve(uart10, &row));
    try std.testing.expectEqual(err_mod.not_found, if_ra8_cgc.abi.fw_clock_ra8_resolve(i2c3, &row));
    try std.testing.expectEqual(err_mod.not_found, if_ra8_cgc.abi.fw_clock_ra8_resolve(core1, &row));
}

test "resolve rejects an out-of-range kind and a NULL row" {
    const good: fw_clock.Module = .{ .kind = fw_clock_module_uart, .index = 0 };
    const bad: fw_clock.Module = .{
        .kind = @intCast(fw_clock.ModuleKind.count),
        .index = 0,
    };
    var row: if_ra8_cgc.Row = .{};

    try std.testing.expectEqual(err_mod.invalid_arg, if_ra8_cgc.abi.fw_clock_ra8_resolve(good, null));
    try std.testing.expectEqual(err_mod.invalid_arg, if_ra8_cgc.abi.fw_clock_ra8_resolve(bad, &row));
}

test "the bind helper produces a bound handle" {
    var clk: fw_clock.Clock = .{};
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_bind(&clk));
    try std.testing.expect(clk.bound);
    try std.testing.expectEqual(if_ra8_cgc.abi.fw_clock_ra8_iface(), clk.iface);
    try std.testing.expectEqual(err_mod.invalid_arg, if_ra8_cgc.abi.fw_clock_ra8_bind(null));
}

test "a grounded row reads a nonzero rate through the facade" {
    var clk: fw_clock.Clock = .{};
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_bind(&clk));

    const uart0: fw_clock.Module = .{ .kind = fw_clock_module_uart, .index = 0 };
    const core0: fw_clock.Module = .{ .kind = fw_clock_module_core, .index = 0 };
    var hz: u32 = 0;

    try std.testing.expectEqual(err_mod.ok, fw_clock.rateFor(&clk, uart0, &hz));
    try std.testing.expect(hz > 0);
    hz = 0;
    try std.testing.expectEqual(err_mod.ok, fw_clock.rateFor(&clk, core0, &hz));
    try std.testing.expect(hz > 0);
}

test "a gate-only row refuses a rate rather than inventing one" {
    var clk: fw_clock.Clock = .{};
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_bind(&clk));

    const display0: fw_clock.Module = .{ .kind = fw_clock_module_display, .index = 0 };
    var hz: u32 = 0;

    try std.testing.expectEqual(err_mod.not_supported, fw_clock.rateFor(&clk, display0, &hz));
    try std.testing.expectEqual(@as(u32, 0), hz);
}

test "a row with no module-stop bit refuses to gate" {
    var clk: fw_clock.Clock = .{};
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_bind(&clk));

    const core0: fw_clock.Module = .{ .kind = fw_clock_module_core, .index = 0 };
    const memory0: fw_clock.Module = .{ .kind = fw_clock_module_memory, .index = 0 };
    const timer0: fw_clock.Module = .{ .kind = fw_clock_module_timer, .index = 0 };

    try std.testing.expectEqual(err_mod.not_supported, fw_clock.enable(&clk, core0));
    try std.testing.expectEqual(err_mod.not_supported, fw_clock.disable(&clk, memory0));
    try std.testing.expectEqual(err_mod.not_found, fw_clock.enable(&clk, timer0));
}

test "has_module separates resolvable rows from absent ones" {
    var clk: fw_clock.Clock = .{};
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_bind(&clk));

    const uart9: fw_clock.Module = .{ .kind = fw_clock_module_uart, .index = 9 };
    const usb0: fw_clock.Module = .{ .kind = fw_clock_module_usb, .index = 0 };
    var present = false;

    try std.testing.expectEqual(err_mod.ok, fw_clock.hasModule(&clk, uart9, &present));
    try std.testing.expect(present);
    present = true;
    try std.testing.expectEqual(err_mod.ok, fw_clock.hasModule(&clk, usb0, &present));
    try std.testing.expect(!present);
}

test "require compares a floor against the rate actually read" {
    var clk: fw_clock.Clock = .{};
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_bind(&clk));

    const uart0: fw_clock.Module = .{ .kind = fw_clock_module_uart, .index = 0 };
    var hz: u32 = 0;
    try std.testing.expectEqual(err_mod.ok, fw_clock.rateFor(&clk, uart0, &hz));

    var got: u32 = 0;
    try std.testing.expectEqual(err_mod.ok, fw_clock.require(&clk, uart0, hz, &got));
    try std.testing.expectEqual(hz, got);
    got = 0;
    try std.testing.expectEqual(err_mod.not_supported, fw_clock.require(&clk, uart0, hz + 1, &got));
    try std.testing.expectEqual(hz, got);
}

test "dma 0..1 map to DMAC0/DTC0 (MSTPA22) and DMAC1/DTC1 (MSTPA23)" {
    const dma0: fw_clock.Module = .{ .kind = fw_clock_module_dma, .index = 0 };
    const dma1: fw_clock.Module = .{ .kind = fw_clock_module_dma, .index = 1 };
    const dma2: fw_clock.Module = .{ .kind = fw_clock_module_dma, .index = 2 };
    var row: if_ra8_cgc.Row = .{};

    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(dma0, &row));
    try std.testing.expectEqual(soc.mstp.ra8_mstp_dmac0_dtc0, row.gate);
    try std.testing.expectEqual(err_mod.ok, if_ra8_cgc.abi.fw_clock_ra8_resolve(dma1, &row));
    try std.testing.expectEqual(soc.mstp.ra8_mstp_dmac1_dtc1, row.gate);
    try std.testing.expectEqual(err_mod.not_found, if_ra8_cgc.abi.fw_clock_ra8_resolve(dma2, &row));
}
