// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_riic_peripheral.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");
const soc = @import("soc_ra8");

const k_t_ch: u8 = 0;
const k_t_ch_bad: u8 = 3;
const k_t_addr: u8 = 0x42;
const k_t_addr_bad: u8 = 0x80;
const k_t_slot_bad: c_uint = 3;
const k_t_sarl_exp: u8 = 0x84;
const k_t_byte_a: u8 = 0xAB;
const k_t_byte_b: u8 = 0x55;
const k_t_byte_c: u8 = 0x3C;

const k_t_cap: u32 = 3;
const k_t_cap_big: u32 = 8;
const k_t_buf_len: usize = 4;
const k_t_tx_len: usize = 3;

var s_cb_event: c.ra8_i2c_peripheral_event_t = c.k_ra8_i2c_peripheral_event_none;
var s_cb_ctx: ?*anyopaque = null;
var s_cb_count: u32 = 0;
var s_ctx_token: u8 = 0;

fn i2cRegs(ch: u8) *volatile soc.i2c.r_i2c_regs_t {
    return @ptrCast(soc.i2c.ra8_i2c_regs(ch).?);
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_i2c_peripheral_deinit(k_t_ch);
}

fn makeCfg() c.ra8_i2c_peripheral_cfg_t {
    return .{
        .own_addr_7b = k_t_addr,
        .slot = c.k_ra8_i2c_peripheral_slot_0,
        .general_call = false,
        .clock_stretch = false,
        .irq_enable = false,
    };
}

fn recordCb(ctx: ?*anyopaque, event: c.ra8_i2c_peripheral_event_t) callconv(.c) void {
    s_cb_event = event;
    s_cb_ctx = ctx;
    s_cb_count += 1;
}

fn resetCb() void {
    s_cb_event = c.k_ra8_i2c_peripheral_event_none;
    s_cb_ctx = null;
    s_cb_count = 0;
}

test "pred poll_done MC/DC" {
    try std.testing.expect(!c.priv_ra8_i2c_internal_peripheral_poll_done(0, 0));
    try std.testing.expect(c.priv_ra8_i2c_internal_peripheral_poll_done(soc.i2c.k_ra8_i2c_msk_icsr1_aas0, 0));
    try std.testing.expect(c.priv_ra8_i2c_internal_peripheral_poll_done(0, soc.i2c.k_ra8_i2c_msk_icsr2_stop));
}

test "pred rx_continue MC/DC" {
    try std.testing.expect(c.priv_ra8_i2c_internal_peripheral_rx_continue(0, 0, k_t_cap));
    try std.testing.expect(!c.priv_ra8_i2c_internal_peripheral_rx_continue(soc.i2c.k_ra8_i2c_msk_icsr2_stop, 0, k_t_cap));
    try std.testing.expect(!c.priv_ra8_i2c_internal_peripheral_rx_continue(0, k_t_cap, k_t_cap));
}

test "pred tx_done MC/DC" {
    try std.testing.expect(!c.priv_ra8_i2c_internal_peripheral_tx_done(0));
    try std.testing.expect(c.priv_ra8_i2c_internal_peripheral_tx_done(soc.i2c.k_ra8_i2c_msk_icsr2_nackf));
    try std.testing.expect(c.priv_ra8_i2c_internal_peripheral_tx_done(soc.i2c.k_ra8_i2c_msk_icsr2_tend));
}

test "pred tx_continue MC/DC" {
    try std.testing.expect(c.priv_ra8_i2c_internal_peripheral_tx_continue(0, 0, k_t_tx_len));
    try std.testing.expect(!c.priv_ra8_i2c_internal_peripheral_tx_continue(soc.i2c.k_ra8_i2c_msk_icsr2_nackf, 0, k_t_tx_len));
    try std.testing.expect(!c.priv_ra8_i2c_internal_peripheral_tx_continue(0, k_t_tx_len, k_t_tx_len));
}

test "target_init slot 0" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));

    const reg_ptr = soc.i2c.ra8_i2c_regs(k_t_ch);
    try std.testing.expect(reg_ptr != null);
    const reg: *volatile soc.i2c.r_i2c_regs_t = @ptrCast(reg_ptr);
    try std.testing.expectEqual(k_t_sarl_exp, reg.SARL0);
    try std.testing.expectEqual(@as(u8, 0), reg.SARU0);
    try std.testing.expectEqual(@as(u8, soc.i2c.k_ra8_i2c_msk_icser_sar0e), reg.ICSER);
}

test "target_init slot 1 + slot 2" {
    prep();

    var cfg = makeCfg();
    cfg.slot = c.k_ra8_i2c_peripheral_slot_1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    try std.testing.expectEqual(k_t_sarl_exp, reg.SARL1);
    try std.testing.expectEqual(@as(u8, soc.i2c.k_ra8_i2c_msk_icser_sar1e), reg.ICSER);

    prep();
    cfg.slot = c.k_ra8_i2c_peripheral_slot_2;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    try std.testing.expectEqual(k_t_sarl_exp, reg.SARL2);
    try std.testing.expectEqual(@as(u8, soc.i2c.k_ra8_i2c_msk_icser_sar2e), reg.ICSER);
}

test "target_init general-call + clock stretch" {
    prep();

    var cfg = makeCfg();
    cfg.general_call = true;
    cfg.clock_stretch = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));

    const reg = i2cRegs(k_t_ch);
    try std.testing.expectEqual(
        @as(u8, soc.i2c.k_ra8_i2c_msk_icser_sar0e | soc.i2c.k_ra8_i2c_msk_icser_gcae),
        reg.ICSER,
    );
    try std.testing.expect((reg.ICMR3 & @as(u8, soc.i2c.k_ra8_i2c_msk_icmr3_wait)) != 0);
}

test "target_init rejects bad args" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_peripheral_init(k_t_ch, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_peripheral_init(k_t_ch_bad, &cfg));

    var bad = makeCfg();
    bad.own_addr_7b = k_t_addr_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_peripheral_init(k_t_ch, &bad));

    bad = makeCfg();
    bad.slot = @intCast(k_t_slot_bad);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_peripheral_init(k_t_ch, &bad));
}

test "target_deinit clears state" {
    prep();

    var cfg = makeCfg();
    cfg.clock_stretch = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_deinit(k_t_ch));

    const reg = i2cRegs(k_t_ch);
    try std.testing.expectEqual(@as(u8, 0), reg.ICSER);
    try std.testing.expect((reg.ICMR3 & @as(u8, soc.i2c.k_ra8_i2c_msk_icmr3_wait)) == 0);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_i2c_peripheral_deinit(k_t_ch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_peripheral_deinit(k_t_ch_bad));
}

test "target_poll controller-write event" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR1 = soc.i2c.k_ra8_i2c_msk_icsr1_aas0;
    reg.ICCR2 = 0;

    var ev: c.ra8_i2c_peripheral_event_t = c.k_ra8_i2c_peripheral_event_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_poll(k_t_ch, &ev));
    try std.testing.expectEqual(c.k_ra8_i2c_peripheral_event_write, ev);
}

test "target_poll controller-read event" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR1 = soc.i2c.k_ra8_i2c_msk_icsr1_aas0;
    reg.ICCR2 = soc.i2c.k_ra8_i2c_msk_iccr2_trs;

    var ev: c.ra8_i2c_peripheral_event_t = c.k_ra8_i2c_peripheral_event_none;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_poll(k_t_ch, &ev));
    try std.testing.expectEqual(c.k_ra8_i2c_peripheral_event_read, ev);
}

test "target_poll none on stop" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR1 = 0;
    reg.ICSR2 = soc.i2c.k_ra8_i2c_msk_icsr2_stop;

    var ev: c.ra8_i2c_peripheral_event_t = c.k_ra8_i2c_peripheral_event_read;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_poll(k_t_ch, &ev));
    try std.testing.expectEqual(c.k_ra8_i2c_peripheral_event_none, ev);
}

test "target_poll exhausts its budget without an event" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR1 = 0;
    reg.ICSR2 = 0;

    var ev: c.ra8_i2c_peripheral_event_t = c.k_ra8_i2c_peripheral_event_read;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_poll(k_t_ch, &ev));
    try std.testing.expectEqual(c.k_ra8_i2c_peripheral_event_none, ev);
}

test "target_poll rejects" {
    prep();

    var ev: c.ra8_i2c_peripheral_event_t = c.k_ra8_i2c_peripheral_event_none;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_i2c_peripheral_poll(k_t_ch, &ev));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_peripheral_poll(k_t_ch, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_peripheral_poll(k_t_ch_bad, &ev));
}

test "target_receive fills to capacity" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR2 = soc.i2c.k_ra8_i2c_msk_icsr2_rdrf;
    reg.ICDRR = k_t_byte_a;

    var buf: [k_t_buf_len]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_receive(k_t_ch, &buf, k_t_cap, &got));
    try std.testing.expectEqual(k_t_cap, got);
    try std.testing.expectEqual(k_t_byte_a, buf[0]);
    try std.testing.expectEqual(k_t_byte_a, buf[k_t_cap - 1]);
    try std.testing.expect((reg.ICSR2 & @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_stop)) == 0);
}

test "target_receive stops on STOP" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR2 = @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_rdrf) | @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_stop);
    reg.ICDRR = k_t_byte_b;

    var buf: [k_t_buf_len]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_receive(k_t_ch, &buf, k_t_cap_big, &got));
    try std.testing.expectEqual(@as(u32, 1), got);
    try std.testing.expectEqual(k_t_byte_b, buf[0]);
}

test "target_receive rejects + timeout" {
    prep();

    var buf: [k_t_buf_len]u8 = @splat(0);
    var got: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_i2c_peripheral_receive(k_t_ch, &buf, k_t_cap, &got),
    );

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_peripheral_receive(k_t_ch, null, k_t_cap, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_peripheral_receive(k_t_ch, &buf, 0, &got));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_i2c_peripheral_receive(k_t_ch, &buf, k_t_cap, &got));
    try std.testing.expectEqual(@as(u32, 0), got);
}

test "target_transmit sends all bytes" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR2 = @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_tdre) | @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_tend);

    const data = [k_t_tx_len]u8{ k_t_byte_a, k_t_byte_b, k_t_byte_c };
    var sent: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_transmit(k_t_ch, &data, k_t_tx_len, &sent));
    try std.testing.expectEqual(@as(u32, k_t_tx_len), sent);
    try std.testing.expectEqual(k_t_byte_c, reg.ICDRT);
    try std.testing.expect((reg.ICSR2 & @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_nackf)) == 0);
}

test "target_transmit NACK before first byte" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR2 = @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_tdre) | @as(u8, soc.i2c.k_ra8_i2c_msk_icsr2_nackf);

    const data = [k_t_tx_len]u8{ k_t_byte_a, k_t_byte_b, k_t_byte_c };
    var sent: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_transmit(k_t_ch, &data, k_t_tx_len, &sent));
    try std.testing.expectEqual(@as(u32, 0), sent);
}

test "target_transmit completion timeout" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    const reg = i2cRegs(k_t_ch);
    reg.ICSR2 = soc.i2c.k_ra8_i2c_msk_icsr2_tdre;

    const data = [k_t_tx_len]u8{ k_t_byte_a, k_t_byte_b, k_t_byte_c };
    var sent: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_i2c_peripheral_transmit(k_t_ch, &data, k_t_tx_len, &sent),
    );
    try std.testing.expectEqual(@as(u32, k_t_tx_len), sent);
}

test "target_transmit rejects" {
    prep();

    const data = [k_t_tx_len]u8{ k_t_byte_a, k_t_byte_b, k_t_byte_c };
    var sent: u32 = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_i2c_peripheral_transmit(k_t_ch, &data, k_t_tx_len, &sent),
    );

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_i2c_peripheral_transmit(k_t_ch, null, k_t_tx_len, &sent));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_i2c_peripheral_transmit(k_t_ch, &data, 0, &sent));
}

test "init irq_enable arms ICIER" {
    prep();

    var cfg = makeCfg();
    cfg.irq_enable = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));

    const reg = i2cRegs(k_t_ch);
    const arm: u8 = (@as(u8, 1) << @intCast(soc.i2c.k_ra8_i2c_icier_rie_pos)) |
        (@as(u8, 1) << @intCast(soc.i2c.k_ra8_i2c_icier_tie_pos)) |
        (@as(u8, 1) << @intCast(soc.i2c.k_ra8_i2c_icier_spie_pos));
    try std.testing.expectEqual(arm, reg.ICIER & arm);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_deinit(k_t_ch));
    try std.testing.expectEqual(@as(u8, 0), reg.ICIER & arm);
}

test "attach_handler stores + rejects" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_i2c_peripheral_attach_handler(k_t_ch_bad, recordCb, &s_ctx_token),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_peripheral_attach_handler(k_t_ch, recordCb, &s_ctx_token),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_attach_handler(k_t_ch, null, null));
}

test "dispatch fires write" {
    prep();
    resetCb();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_peripheral_attach_handler(k_t_ch, recordCb, &s_ctx_token),
    );

    const reg = i2cRegs(k_t_ch);
    reg.ICSR1 = soc.i2c.k_ra8_i2c_msk_icsr1_aas0;
    reg.ICCR2 = 0;

    c.ra8_i2c_peripheral_dispatch(k_t_ch);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(c.k_ra8_i2c_peripheral_event_write, s_cb_event);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_ctx_token)), s_cb_ctx);
}

test "dispatch fires read" {
    prep();
    resetCb();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_peripheral_attach_handler(k_t_ch, recordCb, &s_ctx_token),
    );

    const reg = i2cRegs(k_t_ch);
    reg.ICSR1 = soc.i2c.k_ra8_i2c_msk_icsr1_aas0;
    reg.ICCR2 = soc.i2c.k_ra8_i2c_msk_iccr2_trs;

    c.ra8_i2c_peripheral_dispatch(k_t_ch);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(c.k_ra8_i2c_peripheral_event_read, s_cb_event);
}

test "dispatch fires stop" {
    prep();
    resetCb();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_peripheral_attach_handler(k_t_ch, recordCb, &s_ctx_token),
    );

    const reg = i2cRegs(k_t_ch);
    reg.ICSR1 = 0;
    reg.ICSR2 = soc.i2c.k_ra8_i2c_msk_icsr2_stop;

    c.ra8_i2c_peripheral_dispatch(k_t_ch);
    try std.testing.expectEqual(@as(u32, 1), s_cb_count);
    try std.testing.expectEqual(c.k_ra8_i2c_peripheral_event_stop, s_cb_event);
}

test "dispatch none + guards" {
    prep();
    resetCb();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_init(k_t_ch, &cfg));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_peripheral_attach_handler(k_t_ch, recordCb, &s_ctx_token),
    );
    const reg = i2cRegs(k_t_ch);
    reg.ICSR1 = 0;
    reg.ICSR2 = 0;
    c.ra8_i2c_peripheral_dispatch(k_t_ch);
    try std.testing.expectEqual(@as(u32, 0), s_cb_count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_attach_handler(k_t_ch, null, null));
    reg.ICSR1 = soc.i2c.k_ra8_i2c_msk_icsr1_aas0;
    c.ra8_i2c_peripheral_dispatch(k_t_ch);
    try std.testing.expectEqual(@as(u32, 0), s_cb_count);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_i2c_peripheral_attach_handler(k_t_ch, recordCb, &s_ctx_token),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_peripheral_deinit(k_t_ch));
    c.ra8_i2c_peripheral_dispatch(k_t_ch);
    try std.testing.expectEqual(@as(u32, 0), s_cb_count);

    c.ra8_i2c_peripheral_dispatch(k_t_ch_bad);
    try std.testing.expectEqual(@as(u32, 0), s_cb_count);
}
