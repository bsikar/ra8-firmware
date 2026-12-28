//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the IIC_B (I3C in I2C-only mode) controller driver.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");
const fixture = @import("test_ra8_i3c_i2c_fixture.zig");

const payload = [_]u8{
    @intCast(fixture.ra8_i3c_i2c_test_byte_a),
    @intCast(fixture.ra8_i3c_i2c_test_byte_b),
};

var long_buffer: [fixture.ra8_i3c_i2c_test_long_len]u8 = @splat(0);

const iic_b_cfg: ht.Ra8I3cI2cCfg = .{
    .bus_hz = @intCast(ht.ra8_i3c_i2c_speed_fast),
    .pclka_hz = 60000000,
};

var nack_ch: u8 = 0;

fn primeNtst(channel: u8) void {
    const reg = soc.i3c_i2c.i3c_i2c_regs(channel);
    reg.?.*.NTST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0);
    reg.?.*.BCST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref);
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn i3cNackHook() void {
    const reg = soc.i3c_i2c.i3c_i2c_regs(nack_ch);
    if (reg != null) {
        reg.?.*.BST = reg.?.*.BST | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bst_nackdf);
    }
}

fn i3cNackHookArm(channel: u8) void {
    nack_ch = channel;
    mocks.ra8_fake_mmio_set_poll_hook(i3cNackHook);
}

fn i3cNackHookDisarm() void {
    mocks.ra8_fake_mmio_set_poll_hook(null);
}

test "ra8_i3c_i2c_init: BCTL.BUSE set, STDBR programmed" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    const reg = soc.i3c_i2c.i3c_i2c_regs(0);
    try std.testing.expect((reg.?.*.BCTL & @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bctl_buse)) != 0);
    try std.testing.expect(reg.?.*.STDBR != 0);
}

test "ra8_i3c_i2c_init: bad inputs rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_i3c_i2c_init(0, null));
    var bad = iic_b_cfg;
    bad.bus_hz = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_i2c_init(0, &bad));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_i3c_i2c_init(@intCast(fixture.ra8_i3c_i2c_test_ch_oor), &iic_b_cfg),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_i3c_i2c_init(@intCast(fixture.ra8_i3c_i2c_test_ch_huge), &iic_b_cfg),
    );
}

test "ra8_i3c_i2c_deinit: BCTL cleared, MSTP gated" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_deinit(0));
    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_i3c, &stopped));
    try std.testing.expect(stopped);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_i3c_i2c_deinit(@intCast(fixture.ra8_i3c_i2c_test_ch_oor)),
    );
}

test "ra8_i3c_i2c_init: propagates both MSTP timeouts" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&soc.mstp.ra8_mstp().*.MSTPCRB, 0));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));

    prep();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&soc.mstp.ra8_mstp().*.MSTPCRB, 1));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));

    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_deinit(0));
}

test "ra8_i3c_i2c_init: reset timeout" {
    prep();
    const reg = soc.i3c_i2c.i3c_i2c_regs(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.RSTCTL));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    mocks.ra8_fake_mmio_reset();
}

test "ra8_i3c_i2c_set_clock: STDBR changes" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    const before = soc.i3c_i2c.i3c_i2c_regs(0).?.*.STDBR;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i3c_i2c_set_clock(0, @intCast(ht.ra8_i3c_i2c_speed_standard), 60000000),
    );
    try std.testing.expect(soc.i3c_i2c.i3c_i2c_regs(0).?.*.STDBR != before);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_i2c_set_clock(0, 0, 60000000));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_i3c_i2c_set_clock(0, 100000, 0));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_i3c_i2c_set_clock(@intCast(fixture.ra8_i3c_i2c_test_ch_oor), 100000, 60000000),
    );
}

test "ra8_i3c_i2c_write: 2-byte payload, START + STOP pulsed" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    primeNtst(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i3c_i2c_write(0, @intCast(fixture.ra8_i3c_i2c_test_target), &payload, 2, false),
    );
    const reg = soc.i3c_i2c.i3c_i2c_regs(0);
    try std.testing.expectEqual(@as(u32, fixture.ra8_i3c_i2c_test_byte_b), reg.?.*.NTDTBP0 & 0xFF);
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), reg.?.*.CNDCTL);
}

test "ra8_i3c_i2c_write: zero-length is a probe" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    primeNtst(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i3c_i2c_write(0, @intCast(fixture.ra8_i3c_i2c_test_target), &payload, 0, false),
    );
}

test "ra8_i3c_i2c_write: null data rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_write(0, @intCast(fixture.ra8_i3c_i2c_test_target), null, 1, false),
    );
}

test "ra8_i3c_i2c_write: channel out of range" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_write(
            @intCast(fixture.ra8_i3c_i2c_test_ch_oor),
            @intCast(fixture.ra8_i3c_i2c_test_target),
            &payload,
            1,
            false,
        ),
    );
}

test "ra8_i3c_i2c_write: TDBEF0 never sets => timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    soc.i3c_i2c.i3c_i2c_regs(0).?.*.BCST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref);
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_i3c_i2c_write(0, @intCast(fixture.ra8_i3c_i2c_test_target), &payload, 1, false),
    );
}

test "ra8_i3c_i2c_write: BCST.BFREF=0 => k_ra8_err_busy" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    soc.i3c_i2c.i3c_i2c_regs(0).?.*.NTST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0);
    soc.i3c_i2c.i3c_i2c_regs(0).?.*.BCST = 0;
    try std.testing.expectEqual(
        fw_core.err.busy,
        hal.abi.ra8_i3c_i2c_write(0, @intCast(fixture.ra8_i3c_i2c_test_target), &payload, 1, false),
    );
}

test "ra8_i3c_i2c_write: NACKDF latched mid-transfer => k_ra8_err_nack + STOP" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    primeNtst(0);
    i3cNackHookArm(0);
    const err = hal.abi.ra8_i3c_i2c_write(
        0,
        @intCast(fixture.ra8_i3c_i2c_test_target),
        &long_buffer,
        @intCast(fixture.ra8_i3c_i2c_test_long_len),
        false,
    );
    i3cNackHookDisarm();
    try std.testing.expectEqual(fw_core.err.nack, err);
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), soc.i3c_i2c.i3c_i2c_regs(0).?.*.CNDCTL);
}

test "ra8_i3c_i2c_write: restart=true holds bus, no STOP issued" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    primeNtst(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i3c_i2c_write(0, @intCast(fixture.ra8_i3c_i2c_test_target), &payload, 1, true),
    );
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_stcnd), soc.i3c_i2c.i3c_i2c_regs(0).?.*.CNDCTL);
}

test "ra8_i3c_i2c_read: 2-byte read returns ok, ACKBT set on last byte" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    primeNtst(0);
    var buf: [2]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i3c_i2c_read(0, @intCast(fixture.ra8_i3c_i2c_test_target), @ptrCast(&buf), 2, false),
    );
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ackctl_acktwp), soc.i3c_i2c.i3c_i2c_regs(0).?.*.ACKCTL);
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), soc.i3c_i2c.i3c_i2c_regs(0).?.*.CNDCTL);
}

test "ra8_i3c_i2c_read: len==0 rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    var buf: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_i3c_i2c_read(0, @intCast(fixture.ra8_i3c_i2c_test_target), @ptrCast(&buf), 0, false),
    );
}

test "ra8_i3c_i2c_read: null buf rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_read(0, @intCast(fixture.ra8_i3c_i2c_test_target), null, 1, false),
    );
}

test "ra8_i3c_i2c_read: channel out of range" {
    prep();
    var buf: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_read(
            @intCast(fixture.ra8_i3c_i2c_test_ch_oor),
            @intCast(fixture.ra8_i3c_i2c_test_target),
            @ptrCast(&buf),
            1,
            false,
        ),
    );
}

test "ra8_i3c_i2c_read: TDBEF0 never sets => timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    soc.i3c_i2c.i3c_i2c_regs(0).?.*.BCST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref);
    var buf: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_i3c_i2c_read(0, @intCast(fixture.ra8_i3c_i2c_test_target), @ptrCast(&buf), 1, false),
    );
}

test "ra8_i3c_i2c_read: BCST.BFREF=0 => k_ra8_err_busy" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    soc.i3c_i2c.i3c_i2c_regs(0).?.*.NTST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0);
    soc.i3c_i2c.i3c_i2c_regs(0).?.*.BCST = 0;
    var buf: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.busy,
        hal.abi.ra8_i3c_i2c_read(0, @intCast(fixture.ra8_i3c_i2c_test_target), @ptrCast(&buf), 1, false),
    );
}

test "ra8_i3c_i2c_transfer: write-then-RESTART-then-read" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    primeNtst(0);
    var rx: u8 = 0;
    const tx = [_]u8{@intCast(fixture.ra8_i3c_i2c_test_byte_c)};
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.abi.ra8_i3c_i2c_transfer(0, @intCast(fixture.ra8_i3c_i2c_test_target), &tx, 1, @ptrCast(&rx), 1),
    );
    try std.testing.expectEqual(@as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_cndctl_spcnd), soc.i3c_i2c.i3c_i2c_regs(0).?.*.CNDCTL);
}

test "ra8_i3c_i2c_transfer: null buffers / zero lens rejected" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    var rx: u8 = 0;

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_i3c_i2c_transfer(0, @intCast(fixture.ra8_i3c_i2c_test_target), null, 0, null, 0),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_transfer(0, @intCast(fixture.ra8_i3c_i2c_test_target), null, 1, @ptrCast(&rx), 1),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_transfer(0, @intCast(fixture.ra8_i3c_i2c_test_target), &payload, 1, null, 1),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_transfer(
            @intCast(fixture.ra8_i3c_i2c_test_ch_oor),
            @intCast(fixture.ra8_i3c_i2c_test_target),
            &payload,
            1,
            @ptrCast(&rx),
            1,
        ),
    );
}

test "ra8_i3c_i2c_transfer: bus-busy => k_ra8_err_busy" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    soc.i3c_i2c.i3c_i2c_regs(0).?.*.NTST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0);
    soc.i3c_i2c.i3c_i2c_regs(0).?.*.BCST = 0;
    var rx: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.busy,
        hal.abi.ra8_i3c_i2c_transfer(0, @intCast(fixture.ra8_i3c_i2c_test_target), &payload, 1, @ptrCast(&rx), 1),
    );
}

test "ra8_i3c_i2c_abort: out-of-range channel rejected" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_i3c_i2c_abort(@intCast(fixture.ra8_i3c_i2c_test_ch_oor)),
    );
}

test "ra8_i3c_i2c_write: long buffer breaks on cleared NTST" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    primeNtst(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&soc.i3c_i2c.i3c_i2c_regs(0).?.*.NTST, 1));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_i3c_i2c_write(
            0,
            @intCast(fixture.ra8_i3c_i2c_test_target),
            &long_buffer,
            @intCast(fixture.ra8_i3c_i2c_test_long_len),
            false,
        ),
    );
}

test "ra8_i3c_i2c_read: long buffer breaks on cleared NTST" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));
    primeNtst(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&soc.i3c_i2c.i3c_i2c_regs(0).?.*.NTST, 2));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_i3c_i2c_read(
            0,
            @intCast(fixture.ra8_i3c_i2c_test_target),
            &long_buffer,
            @intCast(fixture.ra8_i3c_i2c_test_long_len),
            false,
        ),
    );
}

test "iic_b MC/DC: transfer arg-validation 2-cond decisions" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_i3c_i2c_init(0, &iic_b_cfg));

    const tx_buf = [_]u8{@intCast(fixture.ra8_i3c_i2c_test_byte_a)};
    var rx_buf: [1]u8 = @splat(0);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_i3c_i2c_transfer(0, @intCast(fixture.ra8_i3c_i2c_test_target), &tx_buf, 0, &rx_buf, 0),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_transfer(0, @intCast(fixture.ra8_i3c_i2c_test_target), null, 1, &rx_buf, 0),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.abi.ra8_i3c_i2c_transfer(0, @intCast(fixture.ra8_i3c_i2c_test_target), &tx_buf, 0, null, 1),
    );
}

test "iic_b MC/DC: len_buf_invalid AND" {
    var scratch: u8 = 0;
    try std.testing.expect(!hal.helpers.i3c_i2c.lenBufInvalid(0, null));
    try std.testing.expect(hal.helpers.i3c_i2c.lenBufInvalid(4, null));
    try std.testing.expect(!hal.helpers.i3c_i2c.lenBufInvalid(4, &scratch));
}

test "iic_b MC/DC: should_dispatch AND" {
    var cb_dummy: u8 = 0;
    try std.testing.expect(!hal.helpers.i3c_i2c.shouldDispatch(0, &cb_dummy));
    try std.testing.expect(hal.helpers.i3c_i2c.shouldDispatch(0x10, &cb_dummy));
    try std.testing.expect(!hal.helpers.i3c_i2c.shouldDispatch(0x10, null));
}
