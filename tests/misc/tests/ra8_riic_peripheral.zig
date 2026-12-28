// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_riic_peripheral`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const p = @import("periph_test_helpers.zig");
const soc = @import("ra8_regs");

const t_ch: u8 = 0;
const t_ch_bad: u8 = 3;
const t_addr: u8 = 0x42;
const t_addr_bad: u8 = 0x80;
const t_slot_bad: u32 = 3;
const t_sarl_exp: u8 = 0x84;
const t_byte_a: u8 = 0xAB;
const t_byte_b: u8 = 0x55;
const t_byte_c: u8 = 0x3C;

const t_cap: u32 = 3;
const t_cap_big: u32 = 8;
const t_buf_len: usize = 4;
const t_tx_len: usize = 3;

var cb_event: p.Ra8I2cPeripheralEvent = p.ra8_i2c_peripheral_event_none;
var cb_ctx: ?*anyopaque = null;
var cb_count: u32 = 0;
var ctx_token: u8 = 0;

fn i2cRegs(ch: u8) *volatile soc.i2c.RI2cRegs {
    return @ptrCast(soc.i2c.ra8_i2c_regs(ch).?);
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_i2c_peripheral_deinit(t_ch);
}

fn makeCfg() p.Ra8I2cPeripheralCfg {
    return .{
        .own_addr_7b = t_addr,
        .slot = p.ra8_i2c_peripheral_slot_0,
        .general_call = false,
        .clock_stretch = false,
        .irq_enable = false,
    };
}

fn recordCb(ctx: ?*anyopaque, event: p.Ra8I2cPeripheralEvent) callconv(.c) void {
    cb_event = event;
    cb_ctx = ctx;
    cb_count += 1;
}

fn resetCb() void {
    cb_event = p.ra8_i2c_peripheral_event_none;
    cb_ctx = null;
    cb_count = 0;
}

test "pred poll_done MC/DC" {
    try std.testing.expect(!hal.abi.i2c_target_peripheral_poll_done(0, 0));
    try std.testing.expect(hal.abi.i2c_target_peripheral_poll_done(soc.i2c.ra8_i2c_msk_icsr1_aas0, 0));
    try std.testing.expect(hal.abi.i2c_target_peripheral_poll_done(0, soc.i2c.ra8_i2c_msk_icsr2_stop));
}

test "pred rx_continue MC/DC" {
    try std.testing.expect(hal.abi.i2c_target_peripheral_rx_continue(0, 0, t_cap));
    try std.testing.expect(!hal.abi.i2c_target_peripheral_rx_continue(soc.i2c.ra8_i2c_msk_icsr2_stop, 0, t_cap));
    try std.testing.expect(!hal.abi.i2c_target_peripheral_rx_continue(0, t_cap, t_cap));
}

test "pred tx_done MC/DC" {
    try std.testing.expect(!hal.abi.i2c_target_peripheral_tx_done(0));
    try std.testing.expect(hal.abi.i2c_target_peripheral_tx_done(soc.i2c.ra8_i2c_msk_icsr2_nackf));
    try std.testing.expect(hal.abi.i2c_target_peripheral_tx_done(soc.i2c.ra8_i2c_msk_icsr2_tend));
}

test "pred tx_continue MC/DC" {
    try std.testing.expect(hal.abi.i2c_target_peripheral_tx_continue(0, 0, t_tx_len));
    try std.testing.expect(!hal.abi.i2c_target_peripheral_tx_continue(soc.i2c.ra8_i2c_msk_icsr2_nackf, 0, t_tx_len));
    try std.testing.expect(!hal.abi.i2c_target_peripheral_tx_continue(0, t_tx_len, t_tx_len));
}

test "target_init slot 0" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));

    const reg_ptr = soc.i2c.ra8_i2c_regs(t_ch);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.i2c.RI2cRegs = @ptrCast(reg_ptr);
    try std.testing.expectEqual(t_sarl_exp, reg.SARL0);
    try std.testing.expectEqual(@as(u8, 0), reg.SARU0);
    try std.testing.expectEqual(@as(u8, soc.i2c.ra8_i2c_msk_icser_sar0e), reg.ICSER);
}

test "target_init slot 1 + slot 2" {
    prep();

    var cfg = makeCfg();
    cfg.slot = p.ra8_i2c_peripheral_slot_1;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    try std.testing.expectEqual(t_sarl_exp, reg.SARL1);
    try std.testing.expectEqual(@as(u8, soc.i2c.ra8_i2c_msk_icser_sar1e), reg.ICSER);

    prep();
    cfg.slot = p.ra8_i2c_peripheral_slot_2;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    try std.testing.expectEqual(t_sarl_exp, reg.SARL2);
    try std.testing.expectEqual(@as(u8, soc.i2c.ra8_i2c_msk_icser_sar2e), reg.ICSER);
}

test "target_init general-call + clock stretch" {
    prep();

    var cfg = makeCfg();
    cfg.general_call = true;
    cfg.clock_stretch = true;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));

    const reg = i2cRegs(t_ch);
    try std.testing.expectEqual(
        @as(u8, soc.i2c.ra8_i2c_msk_icser_sar0e | soc.i2c.ra8_i2c_msk_icser_gcae),
        reg.ICSER,
    );
    try std.testing.expect((reg.ICMR3 & @as(u8, soc.i2c.ra8_i2c_msk_icmr3_wait)) != 0);
}

test "target_init rejects bad args" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_i2c_peripheral_init(t_ch, null));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_i2c_peripheral_init(t_ch_bad, &cfg));

    var bad = makeCfg();
    bad.own_addr_7b = t_addr_bad;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_i2c_peripheral_init(t_ch, &bad));

    bad = makeCfg();
    bad.slot = @intCast(t_slot_bad);
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_i2c_peripheral_init(t_ch, &bad));
}

test "target_deinit clears state" {
    prep();

    var cfg = makeCfg();
    cfg.clock_stretch = true;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_deinit(t_ch));

    const reg = i2cRegs(t_ch);
    try std.testing.expectEqual(@as(u8, 0), reg.ICSER);
    try std.testing.expect((reg.ICMR3 & @as(u8, soc.i2c.ra8_i2c_msk_icmr3_wait)) == 0);
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_i2c_peripheral_deinit(t_ch));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_i2c_peripheral_deinit(t_ch_bad));
}

test "target_poll controller-write event" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR1 = soc.i2c.ra8_i2c_msk_icsr1_aas0;
    reg.ICCR2 = 0;

    var ev: p.Ra8I2cPeripheralEvent = p.ra8_i2c_peripheral_event_none;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_poll(t_ch, &ev));
    try std.testing.expectEqual(p.ra8_i2c_peripheral_event_write, ev);
}

test "target_poll controller-read event" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR1 = soc.i2c.ra8_i2c_msk_icsr1_aas0;
    reg.ICCR2 = soc.i2c.ra8_i2c_msk_iccr2_trs;

    var ev: p.Ra8I2cPeripheralEvent = p.ra8_i2c_peripheral_event_none;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_poll(t_ch, &ev));
    try std.testing.expectEqual(p.ra8_i2c_peripheral_event_read, ev);
}

test "target_poll none on stop" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR1 = 0;
    reg.ICSR2 = soc.i2c.ra8_i2c_msk_icsr2_stop;

    var ev: p.Ra8I2cPeripheralEvent = p.ra8_i2c_peripheral_event_read;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_poll(t_ch, &ev));
    try std.testing.expectEqual(p.ra8_i2c_peripheral_event_none, ev);
}

test "target_poll exhausts its budget without an event" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR1 = 0;
    reg.ICSR2 = 0;

    var ev: p.Ra8I2cPeripheralEvent = p.ra8_i2c_peripheral_event_read;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_poll(t_ch, &ev));
    try std.testing.expectEqual(p.ra8_i2c_peripheral_event_none, ev);
}

test "target_poll rejects" {
    prep();

    var ev: p.Ra8I2cPeripheralEvent = p.ra8_i2c_peripheral_event_none;
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_i2c_peripheral_poll(t_ch, &ev));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_i2c_peripheral_poll(t_ch, null));
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_i2c_peripheral_poll(t_ch_bad, &ev));
}

test "target_receive fills to capacity" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR2 = soc.i2c.ra8_i2c_msk_icsr2_rdrf;
    reg.ICDRR = t_byte_a;

    var buf: [t_buf_len]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_receive(t_ch, &buf, t_cap, &got));
    try std.testing.expectEqual(t_cap, got);
    try std.testing.expectEqual(t_byte_a, buf[0]);
    try std.testing.expectEqual(t_byte_a, buf[t_cap - 1]);
    try std.testing.expect((reg.ICSR2 & @as(u8, soc.i2c.ra8_i2c_msk_icsr2_stop)) == 0);
}

test "target_receive stops on STOP" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR2 = @as(u8, soc.i2c.ra8_i2c_msk_icsr2_rdrf) | @as(u8, soc.i2c.ra8_i2c_msk_icsr2_stop);
    reg.ICDRR = t_byte_b;

    var buf: [t_buf_len]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_receive(t_ch, &buf, t_cap_big, &got));
    try std.testing.expectEqual(@as(u32, 1), got);
    try std.testing.expectEqual(t_byte_b, buf[0]);
}

test "target_receive rejects + timeout" {
    prep();

    var buf: [t_buf_len]u8 = @splat(0);
    var got: u32 = 0;

    try std.testing.expectEqual(
        err.not_initialized,
        hal.abi.ra8_i2c_peripheral_receive(t_ch, &buf, t_cap, &got),
    );

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));

    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_i2c_peripheral_receive(t_ch, null, t_cap, &got));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_i2c_peripheral_receive(t_ch, &buf, 0, &got));
    try std.testing.expectEqual(err.hw_timeout, hal.abi.ra8_i2c_peripheral_receive(t_ch, &buf, t_cap, &got));
    try std.testing.expectEqual(@as(u32, 0), got);
}

test "target_transmit sends all bytes" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR2 = @as(u8, soc.i2c.ra8_i2c_msk_icsr2_tdre) | @as(u8, soc.i2c.ra8_i2c_msk_icsr2_tend);

    const data = [t_tx_len]u8{ t_byte_a, t_byte_b, t_byte_c };
    var sent: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_transmit(t_ch, &data, t_tx_len, &sent));
    try std.testing.expectEqual(@as(u32, t_tx_len), sent);
    try std.testing.expectEqual(t_byte_c, reg.ICDRT);
    try std.testing.expect((reg.ICSR2 & @as(u8, soc.i2c.ra8_i2c_msk_icsr2_nackf)) == 0);
}

test "target_transmit NACK before first byte" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR2 = @as(u8, soc.i2c.ra8_i2c_msk_icsr2_tdre) | @as(u8, soc.i2c.ra8_i2c_msk_icsr2_nackf);

    const data = [t_tx_len]u8{ t_byte_a, t_byte_b, t_byte_c };
    var sent: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_transmit(t_ch, &data, t_tx_len, &sent));
    try std.testing.expectEqual(@as(u32, 0), sent);
}

test "target_transmit completion timeout" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    const reg = i2cRegs(t_ch);
    reg.ICSR2 = soc.i2c.ra8_i2c_msk_icsr2_tdre;

    const data = [t_tx_len]u8{ t_byte_a, t_byte_b, t_byte_c };
    var sent: u32 = 0;
    try std.testing.expectEqual(
        err.hw_timeout,
        hal.abi.ra8_i2c_peripheral_transmit(t_ch, &data, t_tx_len, &sent),
    );
    try std.testing.expectEqual(@as(u32, t_tx_len), sent);
}

test "target_transmit rejects" {
    prep();

    const data = [t_tx_len]u8{ t_byte_a, t_byte_b, t_byte_c };
    var sent: u32 = 0;

    try std.testing.expectEqual(
        err.not_initialized,
        hal.abi.ra8_i2c_peripheral_transmit(t_ch, &data, t_tx_len, &sent),
    );

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));

    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_i2c_peripheral_transmit(t_ch, null, t_tx_len, &sent));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_i2c_peripheral_transmit(t_ch, &data, 0, &sent));
}

test "init irq_enable arms ICIER" {
    prep();

    var cfg = makeCfg();
    cfg.irq_enable = true;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));

    const reg = i2cRegs(t_ch);
    const arm: u8 = (@as(u8, 1) << @intCast(soc.i2c.ra8_i2c_icier_rie_pos)) |
        (@as(u8, 1) << @intCast(soc.i2c.ra8_i2c_icier_tie_pos)) |
        (@as(u8, 1) << @intCast(soc.i2c.ra8_i2c_icier_spie_pos));
    try std.testing.expectEqual(arm, reg.ICIER & arm);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_deinit(t_ch));
    try std.testing.expectEqual(@as(u8, 0), reg.ICIER & arm);
}

test "attach_handler stores + rejects" {
    prep();

    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_i2c_peripheral_attach_handler(t_ch_bad, recordCb, &ctx_token),
    );
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_i2c_peripheral_attach_handler(t_ch, recordCb, &ctx_token),
    );
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_attach_handler(t_ch, null, null));
}

test "dispatch fires write" {
    prep();
    resetCb();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_i2c_peripheral_attach_handler(t_ch, recordCb, &ctx_token),
    );

    const reg = i2cRegs(t_ch);
    reg.ICSR1 = soc.i2c.ra8_i2c_msk_icsr1_aas0;
    reg.ICCR2 = 0;

    hal.abi.ra8_i2c_peripheral_dispatch(t_ch);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(p.ra8_i2c_peripheral_event_write, cb_event);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&ctx_token)), cb_ctx);
}

test "dispatch fires read" {
    prep();
    resetCb();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_i2c_peripheral_attach_handler(t_ch, recordCb, &ctx_token),
    );

    const reg = i2cRegs(t_ch);
    reg.ICSR1 = soc.i2c.ra8_i2c_msk_icsr1_aas0;
    reg.ICCR2 = soc.i2c.ra8_i2c_msk_iccr2_trs;

    hal.abi.ra8_i2c_peripheral_dispatch(t_ch);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(p.ra8_i2c_peripheral_event_read, cb_event);
}

test "dispatch fires stop" {
    prep();
    resetCb();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_i2c_peripheral_attach_handler(t_ch, recordCb, &ctx_token),
    );

    const reg = i2cRegs(t_ch);
    reg.ICSR1 = 0;
    reg.ICSR2 = soc.i2c.ra8_i2c_msk_icsr2_stop;

    hal.abi.ra8_i2c_peripheral_dispatch(t_ch);
    try std.testing.expectEqual(@as(u32, 1), cb_count);
    try std.testing.expectEqual(p.ra8_i2c_peripheral_event_stop, cb_event);
}

test "dispatch none + guards" {
    prep();
    resetCb();

    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_init(t_ch, &cfg));

    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_i2c_peripheral_attach_handler(t_ch, recordCb, &ctx_token),
    );
    const reg = i2cRegs(t_ch);
    reg.ICSR1 = 0;
    reg.ICSR2 = 0;
    hal.abi.ra8_i2c_peripheral_dispatch(t_ch);
    try std.testing.expectEqual(@as(u32, 0), cb_count);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_attach_handler(t_ch, null, null));
    reg.ICSR1 = soc.i2c.ra8_i2c_msk_icsr1_aas0;
    hal.abi.ra8_i2c_peripheral_dispatch(t_ch);
    try std.testing.expectEqual(@as(u32, 0), cb_count);

    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_i2c_peripheral_attach_handler(t_ch, recordCb, &ctx_token),
    );
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i2c_peripheral_deinit(t_ch));
    hal.abi.ra8_i2c_peripheral_dispatch(t_ch);
    try std.testing.expectEqual(@as(u32, 0), cb_count);

    hal.abi.ra8_i2c_peripheral_dispatch(t_ch_bad);
    try std.testing.expectEqual(@as(u32, 0), cb_count);
}
