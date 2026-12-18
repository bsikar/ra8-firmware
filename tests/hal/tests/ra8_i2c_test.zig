//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the I2C (RIIC) controller driver.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_payload_byte: u8 = 0xA5;
const k_payload_byte_alt: u8 = 0x12;

const k_periph: u8 = 0x50;
const k_ch0: u8 = 0;
const k_ch1: u8 = 1;
const k_ch2: u8 = 2;
const k_ch_oor: u8 = 3;
const k_ch_huge: u8 = 200;
const k_byte_a: u8 = 0xA5;
const k_byte_b: u8 = 0x5A;
const k_rx_byte: u8 = 0xC3;

const k_pclkb_hz: u32 = 50000000;
const k_cks_max: u8 = 7;

const s_i2c_cfg: c.ra8_i2c_cfg_t = .{
    .bus_hz = c.k_ra8_i2c_speed_standard,
    .pclkb_hz = k_pclkb_hz,
};

const s_payload = [_]u8{ k_byte_a, k_byte_b };

fn primeStatus(channel: u8) void {
    const reg = c.ra8_i2c_regs(channel);
    reg.?.*.ICSR2 = @as(u8, c.k_ra8_i2c_msk_icsr2_tdre) |
        @as(u8, c.k_ra8_i2c_msk_icsr2_tend) |
        @as(u8, c.k_ra8_i2c_msk_icsr2_rdrf);
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

var s_nack_ch: u8 = 0;

fn i2cNackHook() callconv(.c) void {
    const reg = c.ra8_i2c_regs(s_nack_ch);
    if (reg != null) {
        const inject: u8 = @as(u8, c.k_ra8_i2c_msk_icsr2_tdre) | @as(u8, c.k_ra8_i2c_msk_icsr2_nackf);
        reg.?.*.ICSR2 = reg.?.*.ICSR2 | inject;
    }
}

fn i2cNackHookArm(channel: u8) void {
    s_nack_ch = channel;
    c.ra8_fake_mmio_set_poll_hook(i2cNackHook);
}

fn i2cNackHookDisarm() void {
    c.ra8_fake_mmio_set_poll_hook(null);
}

fn i2cHoldBusBusyHook() callconv(.c) void {
    const reg = c.ra8_i2c_regs(k_ch0);
    if (reg != null) {
        reg.?.*.ICCR2 = reg.?.*.ICCR2 | @as(u8, c.k_ra8_i2c_msk_iccr2_bbsy);
    }
}

fn i2cCompleteRestartHook() callconv(.c) void {
    const reg = c.ra8_i2c_regs(k_ch0);
    if (reg != null) {
        reg.?.*.ICCR2 = reg.?.*.ICCR2 & ~@as(u8, c.k_ra8_i2c_msk_iccr2_rs);
    }
}

test "ra8_i2c_init: ICE set, bit rate programmed" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch1, &s_i2c_cfg));
    const reg = c.ra8_i2c_regs(k_ch1);
    try std.testing.expect((reg.?.*.ICCR1 & @as(u8, c.k_ra8_i2c_msk_iccr1_ice)) != 0);
    try std.testing.expect(reg.?.*.ICBRL != 0);
    try std.testing.expect(reg.?.*.ICBRH != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_deinit(k_ch1));
}

test "ra8_i2c_init: bad inputs rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_init(k_ch0, null));
    var bad = s_i2c_cfg;
    bad.bus_hz = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_init(k_ch0, &bad));
    bad = s_i2c_cfg;
    bad.pclkb_hz = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_init(k_ch0, &bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_init(k_ch_oor, &s_i2c_cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_init(k_ch_huge, &s_i2c_cfg));
}

test "ra8_i2c_init: propagates MSTP timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRB));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_deinit(k_ch0));
}

test "ra8_i2c_init: Fm+ sets ICFER.FMPE" {
    prep();
    const cfg: c.ra8_i2c_cfg_t = .{
        .bus_hz = c.k_ra8_i2c_speed_fast_plus,
        .pclkb_hz = k_pclkb_hz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch2, &cfg));
    const reg = c.ra8_i2c_regs(k_ch2);
    try std.testing.expect((reg.?.*.ICFER & @as(u8, c.k_ra8_i2c_msk_icfer_fmpe)) != 0);
}

test "ra8_i2c_set_clock: reprograms divider" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_set_clock(k_ch0, c.k_ra8_i2c_speed_fast, k_pclkb_hz),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_i2c_set_clock(k_ch_oor, c.k_ra8_i2c_speed_fast, k_pclkb_hz),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_set_clock(k_ch0, 0, k_pclkb_hz));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_set_clock(k_ch0, 1, std.math.maxInt(u32)));
    const reg = c.ra8_i2c_regs(k_ch0);
    try std.testing.expectEqual(
        k_cks_max,
        (reg.?.*.ICMR1 >> @intCast(c.k_ra8_i2c_icmr1_cks_pos)) & k_cks_max,
    );
}

test "ra8_i2c_deinit: range check" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_deinit(k_ch_oor));
}

test "ra8_i2c_write: write + STOP success" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    primeStatus(k_ch0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_write(k_ch0, k_periph, &s_payload, s_payload.len, true),
    );
    const reg = c.ra8_i2c_regs(k_ch0);
    try std.testing.expect((reg.?.*.ICCR2 & @as(u8, c.k_ra8_i2c_msk_iccr2_sp)) != 0);
}

test "ra8_i2c_write: STOP waits through a staged busy bus" {
    prep();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    primeStatus(k_ch0);
    c.ra8_fake_mmio_set_poll_hook(i2cHoldBusBusyHook);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_write(k_ch0, k_periph, &s_payload, s_payload.len, true),
    );
    c.ra8_fake_mmio_set_poll_hook(null);
}

test "ra8_i2c_write: null / range rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_write(k_ch_oor, k_periph, &s_payload, 1, true));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_write(k_ch0, k_periph, null, 1, true));
}

test "ra8_i2c_write: BBSY set rejects transfer" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    const reg = c.ra8_i2c_regs(k_ch0);
    reg.?.*.ICCR2 = c.k_ra8_i2c_msk_iccr2_bbsy;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_i2c_write(k_ch0, k_periph, &s_payload, 1, true));
}

test "ra8_i2c_read: multi-byte read + STOP" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    primeStatus(k_ch0);
    const reg = c.ra8_i2c_regs(k_ch0);
    reg.?.*.ICDRR = k_rx_byte;
    var buf: [3]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_read(k_ch0, k_periph, &buf, buf.len));
    try std.testing.expectEqual(k_rx_byte, buf[0]);
    try std.testing.expect((reg.?.*.ICCR2 & @as(u8, c.k_ra8_i2c_msk_iccr2_sp)) != 0);
}

test "ra8_i2c_read: single-byte read" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    primeStatus(k_ch0);
    const reg = c.ra8_i2c_regs(k_ch0);
    reg.?.*.ICDRR = k_rx_byte;
    var b: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_read(k_ch0, k_periph, @ptrCast(&b), 1));
    try std.testing.expectEqual(k_rx_byte, b);
}

test "ra8_i2c_read: null / range / zero len rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    var b: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_read(k_ch_oor, k_periph, @ptrCast(&b), 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_read(k_ch0, k_periph, null, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_read(k_ch0, k_periph, @ptrCast(&b), 0));
}

test "ra8_i2c_scan: ACK reported" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    primeStatus(k_ch0);
    var acked: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_scan(k_ch0, k_periph, &acked));
    try std.testing.expect(acked);
}

test "ra8_i2c_scan: NACK reported" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    const reg = c.ra8_i2c_regs(k_ch0);
    reg.?.*.ICSR2 = c.k_ra8_i2c_msk_icsr2_tdre;
    i2cNackHookArm(k_ch0);
    var acked: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_scan(k_ch0, k_periph, &acked));
    i2cNackHookDisarm();
    try std.testing.expect(!acked);
}

test "ra8_i2c_scan: null / range rejected" {
    prep();
    var acked: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_scan(k_ch_oor, k_periph, &acked));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_scan(k_ch0, k_periph, null));
}

test "ra8_i2c_get_errors / clear_errors" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    const reg = c.ra8_i2c_regs(k_ch0);
    reg.?.*.ICSR2 = @as(u8, c.k_ra8_i2c_msk_icsr2_al) | @as(u8, c.k_ra8_i2c_msk_icsr2_nackf);
    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_get_errors(k_ch0, &mask));
    try std.testing.expect((mask & @as(u8, c.k_ra8_i2c_err_arb_lost)) != 0);
    try std.testing.expect((mask & @as(u8, c.k_ra8_i2c_err_nack)) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_clear_errors(k_ch0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_get_errors(k_ch0, &mask));
    try std.testing.expectEqual(@as(u8, c.k_ra8_i2c_err_none), mask);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_get_errors(k_ch0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_get_errors(k_ch_oor, &mask));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_clear_errors(k_ch_oor));
}

test "i2c MC/DC: clk_invalid OR" {
    try std.testing.expect(!c.priv_ra8_i2c_internal_clk_invalid(100000, 50000000));
    try std.testing.expect(c.priv_ra8_i2c_internal_clk_invalid(0, 50000000));
    try std.testing.expect(c.priv_ra8_i2c_internal_clk_invalid(100000, 0));
}

test "i2c MC/DC: transfer arg-validation 2-cond decisions" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    var wr_buf = [_]u8{k_payload_byte};
    var rd_buf: [1]u8 = @splat(0);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_i2c_transfer(k_ch0, k_periph, &wr_buf, 0, &rd_buf, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_i2c_transfer(k_ch0, k_periph, null, 1, &rd_buf, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_i2c_transfer(k_ch0, k_periph, &wr_buf, 0, null, 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_i2c_transfer(k_ch_oor, k_periph, &wr_buf, 1, &rd_buf, 1),
    );
}

test "i2c MC/DC: transfer combined write+read happy path" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    primeStatus(k_ch0);
    const reg = c.ra8_i2c_regs(k_ch0);
    c.ra8_fake_mmio_set_poll_hook(i2cCompleteRestartHook);
    reg.?.*.ICDRR = k_rx_byte;
    var wr_buf = [_]u8{k_payload_byte_alt};
    var rd_buf: [2]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_transfer(k_ch0, k_periph, &wr_buf, wr_buf.len, &rd_buf, rd_buf.len),
    );
    c.ra8_fake_mmio_set_poll_hook(null);
    primeStatus(k_ch0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_transfer(k_ch0, k_periph, &wr_buf, wr_buf.len, null, 0),
    );
}

test "ra8_i2c_write: address timeout -> STOP" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_i2c_write(k_ch0, k_periph, &s_payload, 1, false),
    );
}

test "ra8_i2c_read: RDRF timeout halts drain loop" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    const reg = c.ra8_i2c_regs(k_ch0);
    reg.?.*.ICSR2 = c.k_ra8_i2c_msk_icsr2_tdre;
    var b: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_i2c_read(k_ch0, k_periph, @ptrCast(&b), 1));
}

test "i2c MC/DC: scan address-error AND" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));

    var acked: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_i2c_scan(k_ch0, k_periph, &acked));

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(k_ch0, &s_i2c_cfg));
    i2cNackHookArm(k_ch0);
    acked = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_scan(k_ch0, k_periph, &acked));
    i2cNackHookDisarm();
    try std.testing.expect(!acked);
}
