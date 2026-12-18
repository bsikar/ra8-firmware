//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the MAX17048 fuel-gauge driver.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_fg_version_live: u16 = 0x0012;
const k_fg_version_dead: u16 = 0x0000;
const k_fg_version_float: u16 = 0xFFFF;
const k_fg_soc_57pct: u16 = 0x3980;
const k_fg_vcell_3v7: u16 = 0xBC00;
const k_fg_vcell_3v7_mv: u16 = 3760;
const k_fg_crate_charge: u16 = 0x0064;
const k_fg_crate_dischg: u16 = 0xFF9C;
const k_fg_crate_zero: u16 = 0x0000;

const k_fg_soc_expected_pct: u8 = 0x39;
const k_fg_addr_alt_7b: u8 = 0x2A;

const FakeBus = struct {
    version: u16 = 0,
    vcell: u16 = 0,
    soc: u16 = 0,
    crate: u16 = 0,
    fail_with: c.ra8_err_t = 0,
    last_addr: u8 = 0,
    last_reg: u8 = 0,
    transfers: u32 = 0,
};

var s_bus: FakeBus = .{};

fn fakeTransfer(
    ctx: ?*anyopaque,
    addr: u8,
    wr: [*c]const u8,
    wr_len: u32,
    rd: [*c]u8,
    rd_len: u32,
) callconv(.c) c.ra8_err_t {
    const bus: *FakeBus = @ptrCast(@alignCast(ctx.?));
    bus.transfers += 1;
    bus.last_addr = addr;

    if (bus.fail_with != c.k_ra8_ok) {
        return bus.fail_with;
    }
    if (wr == null or
        wr_len != @as(u32, c.k_ra8_fuelgauge_max17048_reg_ptr_bytes) or
        rd == null or
        rd_len != @as(u32, c.k_ra8_fuelgauge_max17048_reg_bytes))
    {
        return c.k_ra8_err_invalid_arg;
    }

    bus.last_reg = wr[0];
    var value: u16 = 0;
    switch (wr[0]) {
        c.k_ra8_fuelgauge_max17048_reg_version => value = bus.version,
        c.k_ra8_fuelgauge_max17048_reg_vcell => value = bus.vcell,
        c.k_ra8_fuelgauge_max17048_reg_soc => value = bus.soc,
        c.k_ra8_fuelgauge_max17048_reg_crate => value = bus.crate,
        else => return c.k_ra8_err_not_supported,
    }

    rd[0] = @intCast(value >> 8);
    rd[1] = @intCast(value & 0xFF);
    return c.k_ra8_ok;
}

fn internalPrep() void {
    s_bus = .{
        .version = k_fg_version_live,
        .vcell = k_fg_vcell_3v7,
        .soc = k_fg_soc_57pct,
        .crate = k_fg_crate_charge,
    };
}

fn internalCfg(addr_7b: u8) c.ra8_fuelgauge_cfg_t {
    return .{
        .bus = .{
            .write = null,
            .read = null,
            .transfer = fakeTransfer,
            .ctx = &s_bus,
        },
        .target_7b = addr_7b,
    };
}

test "ra8_fuelgauge_open: probes VERSION at the bound address" {
    internalPrep();
    var fg: c.ra8_fuelgauge_t = .{};
    const cfg = internalCfg(k_fg_addr_alt_7b);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_open(&fg, &cfg));
    try std.testing.expectEqual(@as(u8, c.k_ra8_fuelgauge_max17048_reg_version), s_bus.last_reg);
    try std.testing.expectEqual(k_fg_addr_alt_7b, s_bus.last_addr);
    try std.testing.expectEqual(@as(u32, 1), s_bus.transfers);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_close(&fg));
}

test "ra8_fuelgauge_open: bad inputs rejected" {
    internalPrep();
    var fg: c.ra8_fuelgauge_t = .{};
    const cfg = internalCfg(c.k_ra8_fuelgauge_default_addr_7b);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fuelgauge_open(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fuelgauge_open(&fg, null));

    var unfilled = cfg;
    unfilled.bus.transfer = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fuelgauge_open(&fg, &unfilled));
    try std.testing.expectEqual(@as(u32, 0), s_bus.transfers);
}

test "ra8_fuelgauge_open: dead segment rejected" {
    internalPrep();
    var fg: c.ra8_fuelgauge_t = .{};
    const cfg = internalCfg(c.k_ra8_fuelgauge_default_addr_7b);

    s_bus.version = k_fg_version_dead;
    try std.testing.expectEqual(c.k_ra8_err_hw_not_ready, c.ra8_fuelgauge_open(&fg, &cfg));

    s_bus.version = k_fg_version_float;
    try std.testing.expectEqual(c.k_ra8_err_hw_not_ready, c.ra8_fuelgauge_open(&fg, &cfg));

    var st: c.ra8_fuelgauge_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_fuelgauge_read(&fg, &st));
}

test "ra8_fuelgauge_open: transport error forwarded" {
    internalPrep();
    s_bus.fail_with = c.k_ra8_err_nack;
    var fg: c.ra8_fuelgauge_t = .{};
    const cfg = internalCfg(c.k_ra8_fuelgauge_default_addr_7b);
    try std.testing.expectEqual(c.k_ra8_err_nack, c.ra8_fuelgauge_open(&fg, &cfg));
}

test "ra8_fuelgauge_read: decodes SOC, VCELL and CRATE" {
    internalPrep();
    var fg: c.ra8_fuelgauge_t = .{};
    const cfg = internalCfg(c.k_ra8_fuelgauge_default_addr_7b);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_open(&fg, &cfg));

    var st: c.ra8_fuelgauge_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expectEqual(k_fg_soc_expected_pct, st.soc_pct);
    try std.testing.expectEqual(k_fg_vcell_3v7_mv, st.vcell_mv);
    try std.testing.expectEqual(@as(i16, @bitCast(k_fg_crate_charge)), st.crate_raw);
    try std.testing.expect(st.charging);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_close(&fg));
}

test "ra8_fuelgauge_read: charging is the CRATE sign" {
    internalPrep();
    var fg: c.ra8_fuelgauge_t = .{};
    const cfg = internalCfg(c.k_ra8_fuelgauge_default_addr_7b);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_open(&fg, &cfg));

    var st: c.ra8_fuelgauge_state_t = .{};
    s_bus.crate = k_fg_crate_dischg;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expect(!st.charging);
    try std.testing.expect(st.crate_raw < 0);

    s_bus.crate = k_fg_crate_zero;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expect(st.charging);
    try std.testing.expectEqual(@as(i16, 0), st.crate_raw);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_close(&fg));
}

test "ra8_fuelgauge_read: bad inputs and failures" {
    internalPrep();
    var fg: c.ra8_fuelgauge_t = .{};
    const cfg = internalCfg(c.k_ra8_fuelgauge_default_addr_7b);
    var st: c.ra8_fuelgauge_state_t = .{};

    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_open(&fg, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fuelgauge_read(null, &st));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fuelgauge_read(&fg, null));

    st.soc_pct = k_fg_soc_expected_pct;
    s_bus.fail_with = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expectEqual(k_fg_soc_expected_pct, st.soc_pct);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_close(&fg));
}

test "ra8_fuelgauge_close: clears the handle" {
    internalPrep();
    var fg: c.ra8_fuelgauge_t = .{};
    const cfg = internalCfg(c.k_ra8_fuelgauge_default_addr_7b);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fuelgauge_close(null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_fuelgauge_close(&fg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_open(&fg, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fuelgauge_close(&fg));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_fuelgauge_close(&fg));

    var st: c.ra8_fuelgauge_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_fuelgauge_read(&fg, &st));
}
