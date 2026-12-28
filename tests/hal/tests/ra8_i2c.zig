//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the I2C (RIIC) controller driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const payload_byte: u8 = 0xA5;
const payload_byte_alt: u8 = 0x12;

const periph: u8 = 0x50;
const ch0: u8 = 0;
const ch1: u8 = 1;
const ch2: u8 = 2;
const ch_oor: u8 = 3;
const ch_huge: u8 = 200;
const byte_a: u8 = 0xA5;
const byte_b: u8 = 0x5A;
const rx_byte: u8 = 0xC3;

const pclkb_hz_val: u32 = 50000000;
const cks_max: u8 = 7;

const i2c_cfg: hal.i2c.Cfg = .{
    .bus_hz = ht.ra8_i2c_speed_standard,
    .pclkb_hz = pclkb_hz_val,
};

const payload = [_]u8{ byte_a, byte_b };

fn primeStatus(channel: u8) void {
    const reg = soc.i2c.ra8_i2c_regs(channel);
    reg.?.*.ICSR2 = @as(u8, soc.i2c.ra8_i2c_msk_icsr2_tdre) |
        @as(u8, soc.i2c.ra8_i2c_msk_icsr2_tend) |
        @as(u8, soc.i2c.ra8_i2c_msk_icsr2_rdrf);
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

var nack_ch: u8 = 0;

fn i2cNackHook() void {
    const reg = soc.i2c.ra8_i2c_regs(nack_ch);
    if (reg != null) {
        const inject: u8 = @as(u8, soc.i2c.ra8_i2c_msk_icsr2_tdre) | @as(u8, soc.i2c.ra8_i2c_msk_icsr2_nackf);
        reg.?.*.ICSR2 = reg.?.*.ICSR2 | inject;
    }
}

fn i2cNackHookArm(channel: u8) void {
    nack_ch = channel;
    mocks.ra8_fake_mmio_set_poll_hook(i2cNackHook);
}

fn i2cNackHookDisarm() void {
    mocks.ra8_fake_mmio_set_poll_hook(null);
}

fn i2cHoldBusBusyHook() void {
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    if (reg != null) {
        reg.?.*.ICCR2 = reg.?.*.ICCR2 | @as(u8, soc.i2c.ra8_i2c_msk_iccr2_bbsy);
    }
}

fn i2cCompleteRestartHook() void {
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    if (reg != null) {
        reg.?.*.ICCR2 = reg.?.*.ICCR2 & ~@as(u8, soc.i2c.ra8_i2c_msk_iccr2_rs);
    }
}

test "ra8_i2c_init: ICE set, bit rate programmed" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch1, &i2c_cfg));
    const reg = soc.i2c.ra8_i2c_regs(ch1);
    try std.testing.expect((reg.?.*.ICCR1 & @as(u8, soc.i2c.ra8_i2c_msk_iccr1_ice)) != 0);
    try std.testing.expect(reg.?.*.ICBRL != 0);
    try std.testing.expect(reg.?.*.ICBRH != 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_deinit(ch1));
}

test "ra8_i2c_init: bad inputs rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i2c_init(ch0, null));
    var bad = i2c_cfg;
    bad.bus_hz = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i2c_init(ch0, &bad));
    bad = i2c_cfg;
    bad.pclkb_hz = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i2c_init(ch0, &bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i2c_init(ch_oor, &i2c_cfg));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i2c_init(ch_huge, &i2c_cfg));
}

test "ra8_i2c_init: propagates MSTP timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_deinit(ch0));
}

test "ra8_i2c_init: Fm+ sets ICFER.FMPE" {
    prep();
    const cfg: hal.i2c.Cfg = .{
        .bus_hz = ht.ra8_i2c_speed_fast_plus,
        .pclkb_hz = pclkb_hz_val,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch2, &cfg));
    const reg = soc.i2c.ra8_i2c_regs(ch2);
    try std.testing.expect((reg.?.*.ICFER & @as(u8, soc.i2c.ra8_i2c_msk_icfer_fmpe)) != 0);
}

test "ra8_i2c_set_clock: reprograms divider" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_i2c_set_clock(ch0, ht.ra8_i2c_speed_fast, pclkb_hz_val),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_i2c_set_clock(ch_oor, ht.ra8_i2c_speed_fast, pclkb_hz_val),
    );
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i2c_set_clock(ch0, 0, pclkb_hz_val));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i2c_set_clock(ch0, 1, std.math.maxInt(u32)));
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    try std.testing.expectEqual(
        cks_max,
        (reg.?.*.ICMR1 >> @intCast(soc.i2c.ra8_i2c_icmr1_cks_pos)) & cks_max,
    );
}

test "ra8_i2c_deinit: range check" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i2c_deinit(ch_oor));
}

test "ra8_i2c_write: write + STOP success" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    primeStatus(ch0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i2c_write(ch0, periph, &payload, payload.len, true),
    );
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    try std.testing.expect((reg.?.*.ICCR2 & @as(u8, soc.i2c.ra8_i2c_msk_iccr2_sp)) != 0);
}

test "ra8_i2c_write: STOP waits through a staged busy bus" {
    prep();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    primeStatus(ch0);
    mocks.ra8_fake_mmio_set_poll_hook(i2cHoldBusBusyHook);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i2c_write(ch0, periph, &payload, payload.len, true),
    );
    mocks.ra8_fake_mmio_set_poll_hook(null);
}

test "ra8_i2c_write: null / range rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i2c_write(ch_oor, periph, &payload, 1, true));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i2c_write(ch0, periph, null, 1, true));
}

test "ra8_i2c_write: BBSY set rejects transfer" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    reg.?.*.ICCR2 = soc.i2c.ra8_i2c_msk_iccr2_bbsy;
    try std.testing.expectEqual(fw_core.err.busy, hal.abi.ra8_i2c_write(ch0, periph, &payload, 1, true));
}

test "ra8_i2c_read: multi-byte read + STOP" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    primeStatus(ch0);
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    reg.?.*.ICDRR = rx_byte;
    var buf: [3]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_read(ch0, periph, &buf, buf.len));
    try std.testing.expectEqual(rx_byte, buf[0]);
    try std.testing.expect((reg.?.*.ICCR2 & @as(u8, soc.i2c.ra8_i2c_msk_iccr2_sp)) != 0);
}

test "ra8_i2c_read: single-byte read" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    primeStatus(ch0);
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    reg.?.*.ICDRR = rx_byte;
    var b: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_read(ch0, periph, @ptrCast(&b), 1));
    try std.testing.expectEqual(rx_byte, b);
}

test "ra8_i2c_read: null / range / zero len rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    var b: u8 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i2c_read(ch_oor, periph, @ptrCast(&b), 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i2c_read(ch0, periph, null, 1));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i2c_read(ch0, periph, @ptrCast(&b), 0));
}

test "ra8_i2c_scan: ACK reported" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    primeStatus(ch0);
    var acked: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_scan(ch0, periph, &acked));
    try std.testing.expect(acked);
}

test "ra8_i2c_scan: NACK reported" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    reg.?.*.ICSR2 = soc.i2c.ra8_i2c_msk_icsr2_tdre;
    i2cNackHookArm(ch0);
    var acked: bool = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_scan(ch0, periph, &acked));
    i2cNackHookDisarm();
    try std.testing.expect(!acked);
}

test "ra8_i2c_scan: null / range rejected" {
    prep();
    var acked: bool = false;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i2c_scan(ch_oor, periph, &acked));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i2c_scan(ch0, periph, null));
}

test "ra8_i2c_get_errors / clear_errors" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    reg.?.*.ICSR2 = @as(u8, soc.i2c.ra8_i2c_msk_icsr2_al) | @as(u8, soc.i2c.ra8_i2c_msk_icsr2_nackf);
    var mask: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i2c_get_errors(ch0, &mask));
    try std.testing.expect((mask & @as(u8, ht.ra8_i2c_err_arb_lost)) != 0);
    try std.testing.expect((mask & @as(u8, ht.ra8_i2c_err_nack)) != 0);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i2c_clear_errors(ch0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_i2c_get_errors(ch0, &mask));
    try std.testing.expectEqual(@as(u8, ht.ra8_i2c_err_none), mask);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_i2c_get_errors(ch0, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i2c_get_errors(ch_oor, &mask));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_i2c_clear_errors(ch_oor));
}

test "i2c MC/DC: clk_invalid OR" {
    try std.testing.expect(!hal.helpers.i2c.clkInvalid(100000, 50000000));
    try std.testing.expect(hal.helpers.i2c.clkInvalid(0, 50000000));
    try std.testing.expect(hal.helpers.i2c.clkInvalid(100000, 0));
}

test "i2c MC/DC: transfer arg-validation 2-cond decisions" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    var wr_buf = [_]u8{payload_byte};
    var rd_buf: [1]u8 = @splat(0);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_i2c_transfer(ch0, periph, &wr_buf, 0, &rd_buf, 0),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i2c_transfer(ch0, periph, null, 1, &rd_buf, 0),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i2c_transfer(ch0, periph, &wr_buf, 0, null, 1),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i2c_transfer(ch_oor, periph, &wr_buf, 1, &rd_buf, 1),
    );
}

test "i2c MC/DC: transfer combined write+read happy path" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    primeStatus(ch0);
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    mocks.ra8_fake_mmio_set_poll_hook(i2cCompleteRestartHook);
    reg.?.*.ICDRR = rx_byte;
    var wr_buf = [_]u8{payload_byte_alt};
    var rd_buf: [2]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i2c_transfer(ch0, periph, &wr_buf, wr_buf.len, &rd_buf, rd_buf.len),
    );
    mocks.ra8_fake_mmio_set_poll_hook(null);
    primeStatus(ch0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i2c_transfer(ch0, periph, &wr_buf, wr_buf.len, null, 0),
    );
}

test "ra8_i2c_write: address timeout -> STOP" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_i2c_write(ch0, periph, &payload, 1, false),
    );
}

test "ra8_i2c_read: RDRF timeout halts drain loop" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    const reg = soc.i2c.ra8_i2c_regs(ch0);
    reg.?.*.ICSR2 = soc.i2c.ra8_i2c_msk_icsr2_tdre;
    var b: u8 = 0;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_i2c_read(ch0, periph, @ptrCast(&b), 1));
}

test "i2c MC/DC: scan address-error AND" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));

    var acked: bool = false;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_i2c_scan(ch0, periph, &acked));

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_init(ch0, &i2c_cfg));
    i2cNackHookArm(ch0);
    acked = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i2c_scan(ch0, periph, &acked));
    i2cNackHookDisarm();
    try std.testing.expect(!acked);
}
