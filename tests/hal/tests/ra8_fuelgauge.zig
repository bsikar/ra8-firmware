//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the MAX17048 fuel-gauge driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const ht = @import("hal_test_types.zig");
const ext_ic = @import("ra8_ext_ic");

const fg_version_live: u16 = 0x0012;
const fg_version_dead: u16 = 0x0000;
const fg_version_float: u16 = 0xFFFF;
const fg_soc_57pct: u16 = 0x3980;
const fg_vcell_3v7: u16 = 0xBC00;
const fg_vcell_3v7_mv: u16 = 3760;
const fg_crate_charge: u16 = 0x0064;
const fg_crate_dischg: u16 = 0xFF9C;
const fg_crate_zero: u16 = 0x0000;

const fg_soc_expected_pct: u8 = 0x39;
const fg_addr_alt_7b: u8 = 0x2A;

const FakeBus = struct {
    version: u16 = 0,
    vcell: u16 = 0,
    soc: u16 = 0,
    crate: u16 = 0,
    fail_with: fw_core.err.Err = 0,
    last_addr: u8 = 0,
    last_reg: u8 = 0,
    transfers: u32 = 0,
};

var state_bus: FakeBus = .{};

fn fakeTransfer(
    ctx: ?*anyopaque,
    addr: u8,
    wr: ?[*]const u8,
    wr_len: u32,
    rd: ?[*]u8,
    rd_len: u32,
) fw_core.err.Err {
    const bus: *FakeBus = @ptrCast(@alignCast(ctx.?));
    bus.transfers += 1;
    bus.last_addr = addr;

    if (bus.fail_with != fw_core.err.ok) {
        return bus.fail_with;
    }
    if (wr == null or
        wr_len != @as(u32, ext_ic.regs.fuelgauge_max17048.ra8_fuelgauge_max17048_reg_ptr_bytes) or
        rd == null or
        rd_len != @as(u32, ext_ic.regs.fuelgauge_max17048.ra8_fuelgauge_max17048_reg_bytes))
    {
        return fw_core.err.invalid_arg;
    }

    bus.last_reg = wr.?[0];
    var value: u16 = 0;
    switch (wr.?[0]) {
        ext_ic.regs.fuelgauge_max17048.ra8_fuelgauge_max17048_reg_version => value = bus.version,
        ext_ic.regs.fuelgauge_max17048.ra8_fuelgauge_max17048_reg_vcell => value = bus.vcell,
        ext_ic.regs.fuelgauge_max17048.ra8_fuelgauge_max17048_reg_soc => value = bus.soc,
        ext_ic.regs.fuelgauge_max17048.ra8_fuelgauge_max17048_reg_crate => value = bus.crate,
        else => return fw_core.err.not_supported,
    }

    rd.?[0] = @intCast(value >> 8);
    rd.?[1] = @intCast(value & 0xFF);
    return fw_core.err.ok;
}

fn prep() void {
    state_bus = .{
        .version = fg_version_live,
        .vcell = fg_vcell_3v7,
        .soc = fg_soc_57pct,
        .crate = fg_crate_charge,
    };
}

fn cfgHelper(addr_7b: u8) ht.Ra8FuelgaugeCfg {
    return .{
        .bus = .{
            .write = null,
            .read = null,
            .transfer = fakeTransfer,
            .ctx = &state_bus,
        },
        .target_7b = addr_7b,
    };
}

test "ra8_fuelgauge_open: probes VERSION at the bound address" {
    prep();
    var fg: ht.Ra8Fuelgauge = .{};
    const cfg = cfgHelper(fg_addr_alt_7b);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_open(&fg, &cfg));
    try std.testing.expectEqual(@as(u8, ext_ic.regs.fuelgauge_max17048.ra8_fuelgauge_max17048_reg_version), state_bus.last_reg);
    try std.testing.expectEqual(fg_addr_alt_7b, state_bus.last_addr);
    try std.testing.expectEqual(@as(u32, 1), state_bus.transfers);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_close(&fg));
}

test "ra8_fuelgauge_open: bad inputs rejected" {
    prep();
    var fg: ht.Ra8Fuelgauge = .{};
    const cfg = cfgHelper(ht.ra8_fuelgauge_default_addr_7b);
    try std.testing.expectEqual(fw_core.err.null_ptr, ext_ic.abi.ra8_fuelgauge_open(null, &cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, ext_ic.abi.ra8_fuelgauge_open(&fg, null));

    var unfilled = cfg;
    unfilled.bus.transfer = null;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ext_ic.abi.ra8_fuelgauge_open(&fg, &unfilled));
    try std.testing.expectEqual(@as(u32, 0), state_bus.transfers);
}

test "ra8_fuelgauge_open: dead segment rejected" {
    prep();
    var fg: ht.Ra8Fuelgauge = .{};
    const cfg = cfgHelper(ht.ra8_fuelgauge_default_addr_7b);

    state_bus.version = fg_version_dead;
    try std.testing.expectEqual(fw_core.err.hw_not_ready, ext_ic.abi.ra8_fuelgauge_open(&fg, &cfg));

    state_bus.version = fg_version_float;
    try std.testing.expectEqual(fw_core.err.hw_not_ready, ext_ic.abi.ra8_fuelgauge_open(&fg, &cfg));

    var st: ht.Ra8FuelgaugeState = .{};
    try std.testing.expectEqual(fw_core.err.not_initialized, ext_ic.abi.ra8_fuelgauge_read(&fg, &st));
}

test "ra8_fuelgauge_open: transport error forwarded" {
    prep();
    state_bus.fail_with = fw_core.err.nack;
    var fg: ht.Ra8Fuelgauge = .{};
    const cfg = cfgHelper(ht.ra8_fuelgauge_default_addr_7b);
    try std.testing.expectEqual(fw_core.err.nack, ext_ic.abi.ra8_fuelgauge_open(&fg, &cfg));
}

test "ra8_fuelgauge_read: decodes SOC, VCELL and CRATE" {
    prep();
    var fg: ht.Ra8Fuelgauge = .{};
    const cfg = cfgHelper(ht.ra8_fuelgauge_default_addr_7b);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_open(&fg, &cfg));

    var st: ht.Ra8FuelgaugeState = .{};
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expectEqual(fg_soc_expected_pct, st.soc_pct);
    try std.testing.expectEqual(fg_vcell_3v7_mv, st.vcell_mv);
    try std.testing.expectEqual(@as(i16, @bitCast(fg_crate_charge)), st.crate_raw);
    try std.testing.expect(st.charging);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_close(&fg));
}

test "ra8_fuelgauge_read: charging is the CRATE sign" {
    prep();
    var fg: ht.Ra8Fuelgauge = .{};
    const cfg = cfgHelper(ht.ra8_fuelgauge_default_addr_7b);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_open(&fg, &cfg));

    var st: ht.Ra8FuelgaugeState = .{};
    state_bus.crate = fg_crate_dischg;
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expect(!st.charging);
    try std.testing.expect(st.crate_raw < 0);

    state_bus.crate = fg_crate_zero;
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expect(st.charging);
    try std.testing.expectEqual(@as(i16, 0), st.crate_raw);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_close(&fg));
}

test "ra8_fuelgauge_read: bad inputs and failures" {
    prep();
    var fg: ht.Ra8Fuelgauge = .{};
    const cfg = cfgHelper(ht.ra8_fuelgauge_default_addr_7b);
    var st: ht.Ra8FuelgaugeState = .{};

    try std.testing.expectEqual(fw_core.err.not_initialized, ext_ic.abi.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_open(&fg, &cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, ext_ic.abi.ra8_fuelgauge_read(null, &st));
    try std.testing.expectEqual(fw_core.err.null_ptr, ext_ic.abi.ra8_fuelgauge_read(&fg, null));

    st.soc_pct = fg_soc_expected_pct;
    state_bus.fail_with = fw_core.err.hw_timeout;
    try std.testing.expectEqual(fw_core.err.hw_timeout, ext_ic.abi.ra8_fuelgauge_read(&fg, &st));
    try std.testing.expectEqual(fg_soc_expected_pct, st.soc_pct);
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_close(&fg));
}

test "ra8_fuelgauge_close: clears the handle" {
    prep();
    var fg: ht.Ra8Fuelgauge = .{};
    const cfg = cfgHelper(ht.ra8_fuelgauge_default_addr_7b);

    try std.testing.expectEqual(fw_core.err.null_ptr, ext_ic.abi.ra8_fuelgauge_close(null));
    try std.testing.expectEqual(fw_core.err.not_initialized, ext_ic.abi.ra8_fuelgauge_close(&fg));
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_open(&fg, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_fuelgauge_close(&fg));
    try std.testing.expectEqual(fw_core.err.not_initialized, ext_ic.abi.ra8_fuelgauge_close(&fg));

    var st: ht.Ra8FuelgaugeState = .{};
    try std.testing.expectEqual(fw_core.err.not_initialized, ext_ic.abi.ra8_fuelgauge_read(&fg, &st));
}
