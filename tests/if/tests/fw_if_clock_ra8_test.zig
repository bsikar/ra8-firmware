//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Vectors for the RA8 chip adapter behind the neutral clock port.
//! Ported from `tests/if/src/test_fw_if_clock_ra8.c`.

const std = @import("std");
const c = @import("core_if_test_compat");
const soc = @import("soc_ra8");

const k_resolvable = [_]c.fw_clock_module_kind_t{
    c.k_fw_clock_module_core,
    c.k_fw_clock_module_uart,
    c.k_fw_clock_module_spi,
    c.k_fw_clock_module_i2c,
    c.k_fw_clock_module_can,
    c.k_fw_clock_module_adc,
    c.k_fw_clock_module_dac,
    c.k_fw_clock_module_display,
    c.k_fw_clock_module_camera,
    c.k_fw_clock_module_ethernet,
    c.k_fw_clock_module_sdhost,
    c.k_fw_clock_module_crypto,
    c.k_fw_clock_module_memory,
};

const k_absent = [_]c.fw_clock_module_kind_t{
    c.k_fw_clock_module_none,
    c.k_fw_clock_module_timer,
    c.k_fw_clock_module_pwm,
    c.k_fw_clock_module_dma,
    c.k_fw_clock_module_usb,
    c.k_fw_clock_module_rtc,
    c.k_fw_clock_module_watchdog,
};

test "every row this adapter claims resolves at index 0" {
    for (k_resolvable) |kind| {
        const module: c.fw_clock_module_t = .{ .kind = kind, .index = 0 };
        var row = std.mem.zeroes(c.fw_clock_ra8_row_t);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_resolve(module, &row));
        try std.testing.expect(row.has_domain or row.has_gate);
    }
}

test "kinds with no row report not_found, not a zeroed row" {
    for (k_absent) |kind| {
        const module: c.fw_clock_module_t = .{ .kind = kind, .index = 0 };
        var row = std.mem.zeroes(c.fw_clock_ra8_row_t);
        try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_clock_ra8_resolve(module, &row));
        try std.testing.expect(!row.has_domain);
        try std.testing.expect(!row.has_gate);
    }
}

test "uart 0..9 walk SCI0 down to SCI9" {
    const want = [_]soc.mstp.ra8_mstp_t{
        soc.mstp.k_ra8_mstp_sci0, soc.mstp.k_ra8_mstp_sci1, soc.mstp.k_ra8_mstp_sci2, soc.mstp.k_ra8_mstp_sci3, soc.mstp.k_ra8_mstp_sci4,
        soc.mstp.k_ra8_mstp_sci5, soc.mstp.k_ra8_mstp_sci6, soc.mstp.k_ra8_mstp_sci7, soc.mstp.k_ra8_mstp_sci8, soc.mstp.k_ra8_mstp_sci9,
    };

    for (want, 0..) |expected_gate, i| {
        const module: c.fw_clock_module_t = .{
            .kind = c.k_fw_clock_module_uart,
            .index = @intCast(i),
        };
        var row = std.mem.zeroes(c.fw_clock_ra8_row_t);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_resolve(module, &row));
        try std.testing.expectEqual(expected_gate, row.gate);
        try std.testing.expectEqual(c.k_ra8_clock_id_pclka, row.domain);
    }
}

test "i2c, spi, can, sdhost and dac runs match the MSTP table" {
    const i2c2: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_i2c, .index = 2 };
    const spi1: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_spi, .index = 1 };
    const can1: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_can, .index = 1 };
    const sd1: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_sdhost, .index = 1 };
    const dac1: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_dac, .index = 1 };
    var row = std.mem.zeroes(c.fw_clock_ra8_row_t);

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_resolve(i2c2, &row));
    try std.testing.expectEqual(soc.mstp.k_ra8_mstp_iic2, row.gate);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_resolve(spi1, &row));
    try std.testing.expectEqual(soc.mstp.k_ra8_mstp_spi1, row.gate);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_resolve(can1, &row));
    try std.testing.expectEqual(soc.mstp.k_ra8_mstp_canfd1, row.gate);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_resolve(sd1, &row));
    try std.testing.expectEqual(soc.mstp.k_ra8_mstp_sdhi1, row.gate);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_resolve(dac1, &row));
    try std.testing.expectEqual(soc.mstp.k_ra8_mstp_dac12_1, row.gate);
}

test "one past the last instance of a run is not_found" {
    const uart10: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_uart, .index = 10 };
    const i2c3: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_i2c, .index = 3 };
    const core1: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_core, .index = 1 };
    var row = std.mem.zeroes(c.fw_clock_ra8_row_t);

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_clock_ra8_resolve(uart10, &row));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_clock_ra8_resolve(i2c3, &row));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_clock_ra8_resolve(core1, &row));
}

test "resolve rejects an out-of-range kind and a NULL row" {
    const good: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_uart, .index = 0 };
    const bad: c.fw_clock_module_t = .{
        .kind = @intCast(c.K_FW_CLOCK_MODULE_KIND_COUNT),
        .index = 0,
    };
    var row = std.mem.zeroes(c.fw_clock_ra8_row_t);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_clock_ra8_resolve(good, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_clock_ra8_resolve(bad, &row));
}

test "the bind helper produces a bound handle" {
    var clk = std.mem.zeroes(c.fw_clock_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_bind(&clk));
    try std.testing.expect(clk.bound);
    try std.testing.expectEqual(c.fw_clock_ra8_iface(), clk.iface);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_clock_ra8_bind(null));
}

test "a grounded row reads a nonzero rate through the facade" {
    var clk = std.mem.zeroes(c.fw_clock_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_bind(&clk));

    const uart0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_uart, .index = 0 };
    const core0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_core, .index = 0 };
    var hz: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_rate_for(&clk, uart0, &hz));
    try std.testing.expect(hz > 0);
    hz = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_rate_for(&clk, core0, &hz));
    try std.testing.expect(hz > 0);
}

test "a gate-only row refuses a rate rather than inventing one" {
    var clk = std.mem.zeroes(c.fw_clock_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_bind(&clk));

    const display0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_display, .index = 0 };
    var hz: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_clock_rate_for(&clk, display0, &hz));
    try std.testing.expectEqual(@as(u32, 0), hz);
}

test "a row with no module-stop bit refuses to gate" {
    var clk = std.mem.zeroes(c.fw_clock_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_bind(&clk));

    const core0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_core, .index = 0 };
    const memory0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_memory, .index = 0 };
    const timer0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_timer, .index = 0 };

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_clock_enable(&clk, core0));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_clock_disable(&clk, memory0));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.fw_clock_enable(&clk, timer0));
}

test "has_module separates resolvable rows from absent ones" {
    var clk = std.mem.zeroes(c.fw_clock_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_bind(&clk));

    const uart9: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_uart, .index = 9 };
    const usb0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_usb, .index = 0 };
    var present = false;

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_has_module(&clk, uart9, &present));
    try std.testing.expect(present);
    present = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_has_module(&clk, usb0, &present));
    try std.testing.expect(!present);
}

test "require compares a floor against the rate actually read" {
    var clk = std.mem.zeroes(c.fw_clock_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_ra8_bind(&clk));

    const uart0: c.fw_clock_module_t = .{ .kind = c.k_fw_clock_module_uart, .index = 0 };
    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_rate_for(&clk, uart0, &hz));

    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_clock_require(&clk, uart0, hz, &got));
    try std.testing.expectEqual(hz, got);
    got = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.fw_clock_require(&clk, uart0, hz + 1, &got));
    try std.testing.expectEqual(hz, got);
}
