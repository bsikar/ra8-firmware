//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_gpt (General PWM Timer).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");

const channel_valid: u8 = 0;
const channel_middle: u8 = 7;
const channel_last: u8 = 13;
const channel_bad: u8 = 14;
const channel_huge: u8 = 250;

const period_val: u32 = 0xCAFEBABE;
const count: u32 = 0x01234567;
const gtstp1: u32 = 0x00000001;
const gtstr1: u32 = 0x00000001;
const gtcr_saw: u32 = 0x00000001;
const ch7_bit: u32 = 0x00000080;
const gtcr_cst: u32 = 0x00000001;
const duty_a_val: u32 = 0x00010000;
const duty_b_val: u32 = 0x00008000;

var gpt_cb_count: u32 = 0;
var gpt_cb_last_mask: u32 = 0;
var gpt_cb_last_ctx: ?*anyopaque = null;

fn stubGptCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    gpt_cb_count += 1;
    gpt_cb_last_mask = mask;
    gpt_cb_last_ctx = ctx;
}

fn prepW35() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    gpt_cb_count = 0;
    gpt_cb_last_mask = 0;
    gpt_cb_last_ctx = null;
}

fn makeGptCfg() c.Ra8GptCfg {
    return .{
        .mode = c.k_ra8_gpt_mode_saw_pwm,
        .prescaler = c.k_ra8_gpt_ps_div_4,
        .period = period_val,
        .duty_a = duty_a_val,
        .duty_b = duty_b_val,
        .auto_start = true,
    };
}

test "gpt start happy channel 0" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_start_free_run(channel_valid, period_val));
    const reg = c.ra8_gpt(channel_valid);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(period_val, reg.?.*.GTPR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTCNT);
    try std.testing.expectEqual(gtcr_saw, reg.?.*.GTCR);
    try std.testing.expectEqual(gtstr1, reg.?.*.GTSTR);
}

test "gpt start last channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_start_free_run(channel_last, 0));
}

test "gpt start_free_run bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_start_free_run(channel_bad, 0));
}

test "gpt start huge channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_start_free_run(channel_huge, 0));
}

test "gpt stop happy" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_start_free_run(channel_valid, period_val));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_stop(channel_valid));

    const reg = c.ra8_gpt(channel_valid);
    try std.testing.expectEqual(gtstp1, reg.?.*.GTSTP);
}

test "gpt stop bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_stop(channel_bad));
}

test "gpt read happy" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_gpt(channel_valid);
    reg.?.*.GTCNT = count;

    var out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_read(channel_valid, &out));
    try std.testing.expectEqual(count, out);
}

test "gpt read null out" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_read(channel_valid, null));
}

test "gpt read bad channel" {
    c.ra8_fake_mmap_reset();
    var out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_read(channel_bad, &out));
}

test "gpt init configured" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    const reg = c.ra8_gpt(channel_valid);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(period_val, reg.?.*.GTPR);
    try std.testing.expectEqual(period_val, reg.?.*.GTPBR);
    try std.testing.expectEqual(duty_a_val, reg.?.*.GTCCR[0]);
    try std.testing.expectEqual(duty_b_val, reg.?.*.GTCCR[1]);
}

test "gpt init null cfg" {
    prepW35();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_init(channel_valid, null));
}

test "gpt init bad channel" {
    prepW35();
    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_init(channel_bad, &cfg));
}

test "gpt init no autostart" {
    prepW35();
    var cfg = makeGptCfg();
    cfg.auto_start = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));
}

test "gpt deinit" {
    prepW35();
    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_deinit(channel_valid));
}

test "gpt deinit bad channel" {
    prepW35();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_deinit(channel_bad));
}

test "gpt set_period" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_set_period(channel_valid, 0xAABBCCDD));

    const reg = c.ra8_gpt(channel_valid);
    try std.testing.expectEqual(@as(u32, 0xAABBCCDD), reg.?.*.GTPR);
}

test "gpt set_duty A/B" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_set_duty(channel_valid, c.k_ra8_gpt_ccr_a, 0x1234));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_set_duty(channel_valid, c.k_ra8_gpt_ccr_b, 0x5678));

    const reg = c.ra8_gpt(channel_valid);
    try std.testing.expectEqual(@as(u32, 0x1234), reg.?.*.GTCCR[0]);
    try std.testing.expectEqual(@as(u32, 0x5678), reg.?.*.GTCCR[1]);
}

test "gpt set_duty bad sel" {
    prepW35();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_gpt_set_duty(channel_valid, @as(c.Ra8GptCcrSel, 9), 0),
    );
}

test "gpt status read + clear" {
    prepW35();

    const reg = c.ra8_gpt(channel_valid);
    reg.?.*.GTST = @as(u32, c.k_ra8_gpt_status_overflow) | @as(u32, c.k_ra8_gpt_status_ccra);

    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_get_status(channel_valid, &mask));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_gpt_status_overflow) | @as(u32, c.k_ra8_gpt_status_ccra),
        mask,
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_gpt_clear_status(channel_valid, c.k_ra8_gpt_status_overflow),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_get_status(channel_valid, &mask));
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_status_ccra), mask);
}

test "gpt attach + dispatch ovf" {
    prepW35();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.direct.ra8_gpt_attach_handler(channel_valid, stubGptCb, @as(?*anyopaque, @ptrFromInt(0xBEEF))),
    );

    const reg = c.ra8_gpt(channel_valid);
    reg.?.*.GTST = c.k_ra8_gpt_status_overflow;
    hal.direct.ra8_gpt_dispatch_ovf(channel_valid);

    try std.testing.expectEqual(@as(u32, 1), gpt_cb_count);
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_status_overflow), gpt_cb_last_mask);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrFromInt(0xBEEF)), gpt_cb_last_ctx);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTST);
}

test "gpt dispatch und + ccra + ccrb" {
    prepW35();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_attach_handler(channel_valid, stubGptCb, null));

    hal.direct.ra8_gpt_dispatch_und(channel_valid);
    hal.direct.ra8_gpt_dispatch_ccra(channel_valid);
    hal.direct.ra8_gpt_dispatch_ccrb(channel_valid);
    try std.testing.expectEqual(@as(u32, 3), gpt_cb_count);
}

test "gpt dispatch no handler" {
    prepW35();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_attach_handler(channel_valid, null, null));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_attach_handler(channel_middle, null, null));

    hal.direct.ra8_gpt_dispatch_ovf(channel_valid);
    hal.direct.ra8_gpt_dispatch_ovf(channel_bad);
    hal.direct.ra8_gpt_dispatch_ovf(channel_middle);
    try std.testing.expectEqual(@as(u32, 0), gpt_cb_count);
}

test "gpt attach bad channel" {
    prepW35();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_gpt_attach_handler(channel_bad, stubGptCb, null),
    );
}

test "gpt power transition" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_enter_stop(channel_valid));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_exit_stop(channel_valid));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_gpt_enter_stop(channel_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_gpt_exit_stop(channel_bad));
}

test "gpt start_free_run on channel 7 writes CSTOP7 / CSTRT7, not bit 0" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_start_free_run(channel_middle, period_val));
    const reg = c.ra8_gpt(channel_middle);
    try std.testing.expectEqual(ch7_bit, reg.?.*.GTSTP);
    try std.testing.expectEqual(ch7_bit, reg.?.*.GTSTR);
}

test "gpt stop on channel 7 writes CSTOP7" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_stop(channel_middle));
    try std.testing.expectEqual(ch7_bit, c.ra8_gpt(channel_middle).?.*.GTSTP);
}

test "gpt init with auto_start on channel 7 writes CSTRT7" {
    c.ra8_fake_mmap_reset();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_init(channel_middle, &cfg));
    const reg = c.ra8_gpt(channel_middle);
    try std.testing.expectEqual(ch7_bit, reg.?.*.GTSTP);
    try std.testing.expectEqual(ch7_bit, reg.?.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_deinit(channel_middle));
    try std.testing.expectEqual(ch7_bit, reg.?.*.GTSTP);
}

test "gpt start refuses a channel init never configured" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_deinit(channel_middle));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.direct.ra8_gpt_start(channel_middle));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_gpt(channel_middle).?.*.GTSTR);
}

test "gpt start resumes a configured channel and leaves its setup alone" {
    c.ra8_fake_mmap_reset();

    var cfg = makeGptCfg();
    cfg.auto_start = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_init(channel_middle, &cfg));

    const reg = c.ra8_gpt(channel_middle);
    reg.?.*.GTCNT = count;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_start(channel_middle));
    try std.testing.expectEqual(ch7_bit, reg.?.*.GTSTR);
    try std.testing.expectEqual(gtcr_cst, reg.?.*.GTCR & gtcr_cst);
    try std.testing.expectEqual(count, reg.?.*.GTCNT);
    try std.testing.expectEqual(period_val, reg.?.*.GTPR);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_gpt_deinit(channel_middle));
}

test "gpt start bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_gpt_start(channel_bad));
}
