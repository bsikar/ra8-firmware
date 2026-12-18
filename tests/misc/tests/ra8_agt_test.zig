// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_agt.c`.
//! Test declaration order matches `s_test_roster` (MSTP acquire timeout tests must run first).

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_ra8_agt_test_channel_valid: u8 = 0;
const k_ra8_agt_test_channel_middle: u8 = 5;
const k_ra8_agt_test_channel_last: u8 = 9;
const k_ra8_agt_test_channel_bad: u8 = 10;
const k_ra8_agt_test_channel_way: u8 = 200;
const k_ra8_agt_test_reload: u16 = 0x1234;
const k_ra8_agt_test_tstart_bit: u8 = 0x01;

const k_ra8_agt_test_pulse_period: u16 = 0x4000;
const k_ra8_agt_test_pulse_duty: u16 = 0x2000;

const k_ra8_agt_test_cas_reload32: u32 = 0x12345678;
const k_ra8_agt_test_cas_lo16: u16 = 0x5678;
const k_ra8_agt_test_cas_hi16: u16 = 0x1234;
const k_ra8_agt_cascade_lo_channel: u8 = 0;
const k_ra8_agt_cascade_hi_channel: u8 = 1;

var s_agt_cb_count: u32 = 0;
var s_agt_cb_last_ch: u8 = 0;
var s_cas_cb_count: u32 = 0;

fn stubAgtCb(ctx: ?*anyopaque, ch: u8) callconv(.c) void {
    _ = ctx;
    s_agt_cb_count += 1;
    s_agt_cb_last_ch = ch;
}

fn stubCasCb(ctx: ?*anyopaque, ch: u8) callconv(.c) void {
    _ = ctx;
    _ = ch;
    s_cas_cb_count += 1;
}

fn prepW43() void {
    c.ra8_fake_mmap_reset();
    _ = hal.sys.agt.ra8_agt_deinit(k_ra8_agt_test_channel_valid);
    _ = c.ra8_mstp_init();
    s_agt_cb_count = 0;
    s_agt_cb_last_ch = 0;
}

test "agt cascade propagates AGT0 and AGT1 MSTP failures" {
    const cfg: hal.sys.agt.CascadeCfg = .{
        .reload32 = k_ra8_agt_test_cas_reload32,
        .clock = hal.sys.agt.cascade_clk_pclkb,
        .on_underflow = null,
        .ctx = null,
    };

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&soc.mstp.ra8_mstp().*.MSTPCRD, 0));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.sys.agt.ra8_agt_start_cascade(&cfg));

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&soc.mstp.ra8_mstp().*.MSTPCRD, 1));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.sys.agt.ra8_agt_start_cascade(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_deinit(k_ra8_agt_cascade_lo_channel));

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_cascade(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_deinit(k_ra8_agt_cascade_lo_channel));
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_deinit(k_ra8_agt_cascade_hi_channel));
}

test "agt mstp acquire read-back timeout" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRD));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_valid, k_ra8_agt_test_reload),
    );

    const reg: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(k_ra8_agt_test_channel_valid).?);
    try std.testing.expectEqual(@as(u8, 0), reg.AGTCR);
    try std.testing.expectEqual(@as(u16, 0), reg.AGT);

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_valid, k_ra8_agt_test_reload),
    );
    try std.testing.expectEqual(k_ra8_agt_test_reload, reg.AGT);
    try std.testing.expectEqual(k_ra8_agt_test_tstart_bit, reg.AGTCR);
}

test "agt start_free_run happy" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_valid, k_ra8_agt_test_reload),
    );

    const reg: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(k_ra8_agt_test_channel_valid).?);
    try std.testing.expectEqual(k_ra8_agt_test_reload, reg.AGT);
    try std.testing.expectEqual(k_ra8_agt_test_tstart_bit, reg.AGTCR);
    try std.testing.expectEqual(@as(u8, 0), reg.AGTMR1);
    try std.testing.expectEqual(@as(u8, 0), reg.AGTMR2);
}

test "agt start_free_run middle channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_middle, k_ra8_agt_test_reload),
    );
    const reg: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(k_ra8_agt_test_channel_middle).?);
    try std.testing.expectEqual(k_ra8_agt_test_reload, reg.AGT);
}

test "agt start_free_run last channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_last, 0));
}

test "agt start_free_run bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_bad, 0),
    );
}

test "agt start_free_run huge channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_way, 0),
    );
}

test "agt stop happy" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_valid, k_ra8_agt_test_reload),
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_stop(k_ra8_agt_test_channel_valid));

    const reg: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(k_ra8_agt_test_channel_valid).?);
    try std.testing.expectEqual(@as(u8, 0), reg.AGTCR);
}

test "agt stop bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.agt.ra8_agt_stop(k_ra8_agt_test_channel_bad));
}

test "agt deinit" {
    prepW43();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_valid, k_ra8_agt_test_reload),
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_deinit(k_ra8_agt_test_channel_valid));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.agt.ra8_agt_deinit(k_ra8_agt_test_channel_bad));
}

test "agt set_reload + status" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_set_reload(k_ra8_agt_test_channel_valid, 0xBEEF));
    try std.testing.expectEqual(@as(u16, 0xBEEF), soc.agt.ra8_agt(k_ra8_agt_test_channel_valid).?.AGT);

    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_get_status(k_ra8_agt_test_channel_valid, &mask));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.agt.ra8_agt_get_status(k_ra8_agt_test_channel_valid, null));
}

test "agt attach + dispatch" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_attach_handler(stubAgtCb, @ptrFromInt(0x88)));
    hal.sys.agt.ra8_agt_dispatch(k_ra8_agt_test_channel_middle);
    try std.testing.expectEqual(@as(u32, 1), s_agt_cb_count);
    try std.testing.expectEqual(k_ra8_agt_test_channel_middle, s_agt_cb_last_ch);

    hal.sys.agt.ra8_agt_dispatch(k_ra8_agt_test_channel_bad);
    try std.testing.expectEqual(@as(u32, 1), s_agt_cb_count);
}

test "agt power transition" {
    prepW43();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.agt.ra8_agt_start_free_run(k_ra8_agt_test_channel_valid, k_ra8_agt_test_reload),
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_enter_stop(k_ra8_agt_test_channel_valid));
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_exit_stop(k_ra8_agt_test_channel_valid));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.agt.ra8_agt_enter_stop(k_ra8_agt_test_channel_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.sys.agt.ra8_agt_exit_stop(k_ra8_agt_test_channel_bad));
}

test "agt no-mstp channel power" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_deinit(k_ra8_agt_test_channel_middle));
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_enter_stop(k_ra8_agt_test_channel_middle));
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_exit_stop(k_ra8_agt_test_channel_middle));
}

test "agt start_pulse_output compare A" {
    prepW43();
    const cfg: hal.sys.agt.PulseCfg = .{
        .period = k_ra8_agt_test_pulse_period,
        .duty = k_ra8_agt_test_pulse_duty,
        .mode = hal.sys.agt.pulse_mode_continuous,
        .polarity = hal.sys.agt.polarity_active_high,
        .compare = hal.sys.agt.pulse_compare_a,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_pulse_output(k_ra8_agt_test_channel_valid, &cfg));
    const reg: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(k_ra8_agt_test_channel_valid).?);
    try std.testing.expectEqual(@as(u8, 0x01), reg.AGTMR1);
    try std.testing.expectEqual(@as(u8, 0x05), reg.AGTIOC);
    try std.testing.expectEqual(@as(u8, 0x03), reg.AGTCMSR);
    try std.testing.expectEqual(k_ra8_agt_test_pulse_duty, reg.AGTCMA);
    try std.testing.expectEqual(@as(u16, 0xFFFF), reg.AGTCMB);
    try std.testing.expectEqual(k_ra8_agt_test_pulse_period, reg.AGT);
    try std.testing.expectEqual(@as(u8, 0x01), reg.AGTCR);
}

test "agt start_pulse_output compare B + inverted polarity" {
    prepW43();
    const cfg: hal.sys.agt.PulseCfg = .{
        .period = k_ra8_agt_test_pulse_period,
        .duty = k_ra8_agt_test_pulse_duty,
        .mode = hal.sys.agt.pulse_mode_one_shot,
        .polarity = hal.sys.agt.polarity_active_low,
        .compare = hal.sys.agt.pulse_compare_b,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_pulse_output(k_ra8_agt_test_channel_last, &cfg));
    const reg: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(k_ra8_agt_test_channel_last).?);
    try std.testing.expectEqual(@as(u8, 0x04), reg.AGTIOC);
    try std.testing.expectEqual(@as(u8, 0x30), reg.AGTCMSR);
    try std.testing.expectEqual(@as(u16, 0xFFFF), reg.AGTCMA);
    try std.testing.expectEqual(k_ra8_agt_test_pulse_duty, reg.AGTCMB);
}

test "agt start_pulse_output no compare" {
    prepW43();
    const cfg: hal.sys.agt.PulseCfg = .{
        .period = k_ra8_agt_test_pulse_period,
        .duty = 0,
        .mode = hal.sys.agt.pulse_mode_continuous,
        .polarity = hal.sys.agt.polarity_active_high,
        .compare = hal.sys.agt.pulse_compare_none,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_pulse_output(k_ra8_agt_test_channel_valid, &cfg));
    const reg: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(k_ra8_agt_test_channel_valid).?);
    try std.testing.expectEqual(@as(u8, 0x00), reg.AGTCMSR);
    try std.testing.expectEqual(@as(u16, 0xFFFF), reg.AGTCMA);
    try std.testing.expectEqual(@as(u16, 0xFFFF), reg.AGTCMB);
}

test "agt start_pulse_output null cfg" {
    prepW43();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.sys.agt.ra8_agt_start_pulse_output(k_ra8_agt_test_channel_valid, null),
    );
}

test "agt start_pulse_output bad channel" {
    prepW43();
    const cfg: hal.sys.agt.PulseCfg = .{
        .period = 0,
        .duty = 0,
        .mode = hal.sys.agt.pulse_mode_continuous,
        .polarity = hal.sys.agt.polarity_active_high,
        .compare = hal.sys.agt.pulse_compare_none,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.sys.agt.ra8_agt_start_pulse_output(k_ra8_agt_test_channel_bad, &cfg),
    );
}

test "agt start_pulse_output bad compare enum" {
    prepW43();
    const cfg: hal.sys.agt.PulseCfg = .{
        .period = 0,
        .duty = 0,
        .mode = hal.sys.agt.pulse_mode_continuous,
        .polarity = hal.sys.agt.polarity_active_high,
        .compare = 0xFE,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.sys.agt.ra8_agt_start_pulse_output(k_ra8_agt_test_channel_valid, &cfg),
    );
}

test "agt start_pulse_output bad polarity enum" {
    prepW43();
    const cfg: hal.sys.agt.PulseCfg = .{
        .period = 0,
        .duty = 0,
        .mode = hal.sys.agt.pulse_mode_continuous,
        .polarity = 0xFE,
        .compare = hal.sys.agt.pulse_compare_none,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.sys.agt.ra8_agt_start_pulse_output(k_ra8_agt_test_channel_valid, &cfg),
    );
}

test "agt start_cascade happy" {
    prepW43();
    s_cas_cb_count = 0;
    const cfg: hal.sys.agt.CascadeCfg = .{
        .reload32 = k_ra8_agt_test_cas_reload32,
        .clock = hal.sys.agt.cascade_clk_pclkb,
        .on_underflow = stubCasCb,
        .ctx = null,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_cascade(&cfg));
    const lo: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(0).?);
    const hi: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(1).?);
    try std.testing.expectEqual(k_ra8_agt_test_cas_lo16, lo.AGT);
    try std.testing.expectEqual(k_ra8_agt_test_cas_hi16, hi.AGT);
    try std.testing.expectEqual(@as(u8, 0x00), lo.AGTMR1);
    try std.testing.expectEqual(@as(u8, 0x50), hi.AGTMR1);
    try std.testing.expectEqual(@as(u8, 0x01), lo.AGTCR);
    try std.testing.expectEqual(@as(u8, 0x01), hi.AGTCR);
    hal.sys.agt.ra8_agt_dispatch(1);
    try std.testing.expectEqual(@as(u32, 1), s_cas_cb_count);
}

test "agt start_cascade div8" {
    prepW43();
    const cfg: hal.sys.agt.CascadeCfg = .{
        .reload32 = 0x00010001,
        .clock = hal.sys.agt.cascade_clk_pclkb_div8,
        .on_underflow = null,
        .ctx = null,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_cascade(&cfg));
    const lo: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(0).?);
    try std.testing.expectEqual(@as(u8, 0x10), lo.AGTMR1);
}

test "agt start_cascade div2" {
    prepW43();
    const cfg: hal.sys.agt.CascadeCfg = .{
        .reload32 = 0x00010001,
        .clock = hal.sys.agt.cascade_clk_pclkb_div2,
        .on_underflow = null,
        .ctx = null,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_cascade(&cfg));
    const lo: *volatile soc.agt.r_agt_regs_t = @ptrCast(soc.agt.ra8_agt(0).?);
    try std.testing.expectEqual(@as(u8, 0x30), lo.AGTMR1);
}

test "agt start_cascade null cfg" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.agt.ra8_agt_start_cascade(null));
}

test "agt start_cascade bad clock enum" {
    prepW43();
    const cfg: hal.sys.agt.CascadeCfg = .{
        .reload32 = 0,
        .clock = 0xFE,
        .on_underflow = null,
        .ctx = null,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.sys.agt.ra8_agt_start_cascade(&cfg));
}

test "agt start_cascade no callback leaves slot alone" {
    prepW43();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_attach_handler(stubAgtCb, @ptrFromInt(0x99)));
    const cfg: hal.sys.agt.CascadeCfg = .{
        .reload32 = 0,
        .clock = hal.sys.agt.cascade_clk_pclkb,
        .on_underflow = null,
        .ctx = null,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.agt.ra8_agt_start_cascade(&cfg));
    hal.sys.agt.ra8_agt_dispatch(1);
    try std.testing.expectEqual(@as(u32, 1), s_agt_cb_count);
}
