//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_gpt (General PWM Timer).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_channel_valid: u8 = 0;
const k_channel_middle: u8 = 7;
const k_channel_last: u8 = 13;
const k_channel_bad: u8 = 14;
const k_channel_huge: u8 = 250;

const k_period: u32 = 0xCAFEBABE;
const k_count: u32 = 0x01234567;
const k_gtstp1: u32 = 0x00000001;
const k_gtstr1: u32 = 0x00000001;
const k_gtcr_saw: u32 = 0x00000001;
const k_ch7_bit: u32 = 0x00000080;
const k_gtcr_cst: u32 = 0x00000001;
const k_duty_a: u32 = 0x00010000;
const k_duty_b: u32 = 0x00008000;

var s_gpt_cb_count: u32 = 0;
var s_gpt_cb_last_mask: u32 = 0;
var s_gpt_cb_last_ctx: ?*anyopaque = null;

fn stubGptCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    s_gpt_cb_count += 1;
    s_gpt_cb_last_mask = mask;
    s_gpt_cb_last_ctx = ctx;
}

fn prepW35() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_gpt_cb_count = 0;
    s_gpt_cb_last_mask = 0;
    s_gpt_cb_last_ctx = null;
}

fn makeGptCfg() c.ra8_gpt_cfg_t {
    return .{
        .mode = c.k_ra8_gpt_mode_saw_pwm,
        .prescaler = c.k_ra8_gpt_ps_div_4,
        .period = k_period,
        .duty_a = k_duty_a,
        .duty_b = k_duty_b,
        .auto_start = true,
    };
}

test "gpt start happy channel 0" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_start_free_run(k_channel_valid, k_period));
    const reg = c.ra8_gpt(k_channel_valid);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(k_period, reg.?.*.GTPR);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTCNT);
    try std.testing.expectEqual(k_gtcr_saw, reg.?.*.GTCR);
    try std.testing.expectEqual(k_gtstr1, reg.?.*.GTSTR);
}

test "gpt start last channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_start_free_run(k_channel_last, 0));
}

test "gpt start_free_run bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_start_free_run(k_channel_bad, 0));
}

test "gpt start huge channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_start_free_run(k_channel_huge, 0));
}

test "gpt stop happy" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_start_free_run(k_channel_valid, k_period));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_stop(k_channel_valid));

    const reg = c.ra8_gpt(k_channel_valid);
    try std.testing.expectEqual(k_gtstp1, reg.?.*.GTSTP);
}

test "gpt stop bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_stop(k_channel_bad));
}

test "gpt read happy" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_gpt(k_channel_valid);
    reg.?.*.GTCNT = k_count;

    var out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_read(k_channel_valid, &out));
    try std.testing.expectEqual(k_count, out);
}

test "gpt read null out" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_read(k_channel_valid, null));
}

test "gpt read bad channel" {
    c.ra8_fake_mmap_reset();
    var out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_read(k_channel_bad, &out));
}

test "gpt init configured" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_channel_valid, &cfg));

    const reg = c.ra8_gpt(k_channel_valid);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(k_period, reg.?.*.GTPR);
    try std.testing.expectEqual(k_period, reg.?.*.GTPBR);
    try std.testing.expectEqual(k_duty_a, reg.?.*.GTCCR[0]);
    try std.testing.expectEqual(k_duty_b, reg.?.*.GTCCR[1]);
}

test "gpt init null cfg" {
    prepW35();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_init(k_channel_valid, null));
}

test "gpt init bad channel" {
    prepW35();
    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_init(k_channel_bad, &cfg));
}

test "gpt init no autostart" {
    prepW35();
    var cfg = makeGptCfg();
    cfg.auto_start = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_channel_valid, &cfg));
}

test "gpt deinit" {
    prepW35();
    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_channel_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_deinit(k_channel_valid));
}

test "gpt deinit bad channel" {
    prepW35();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_deinit(k_channel_bad));
}

test "gpt set_period" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_channel_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_set_period(k_channel_valid, 0xAABBCCDD));

    const reg = c.ra8_gpt(k_channel_valid);
    try std.testing.expectEqual(@as(u32, 0xAABBCCDD), reg.?.*.GTPR);
}

test "gpt set_duty A/B" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_channel_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_set_duty(k_channel_valid, c.k_ra8_gpt_ccr_a, 0x1234));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_set_duty(k_channel_valid, c.k_ra8_gpt_ccr_b, 0x5678));

    const reg = c.ra8_gpt(k_channel_valid);
    try std.testing.expectEqual(@as(u32, 0x1234), reg.?.*.GTCCR[0]);
    try std.testing.expectEqual(@as(u32, 0x5678), reg.?.*.GTCCR[1]);
}

test "gpt set_duty bad sel" {
    prepW35();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpt_set_duty(k_channel_valid, @as(c.ra8_gpt_ccr_sel_t, 9), 0),
    );
}

test "gpt status read + clear" {
    prepW35();

    const reg = c.ra8_gpt(k_channel_valid);
    reg.?.*.GTST = @as(u32, c.k_ra8_gpt_status_overflow) | @as(u32, c.k_ra8_gpt_status_ccra);

    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_get_status(k_channel_valid, &mask));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_gpt_status_overflow) | @as(u32, c.k_ra8_gpt_status_ccra),
        mask,
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_clear_status(k_channel_valid, c.k_ra8_gpt_status_overflow),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_get_status(k_channel_valid, &mask));
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_status_ccra), mask);
}

test "gpt attach + dispatch ovf" {
    prepW35();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_attach_handler(k_channel_valid, stubGptCb, @as(?*anyopaque, @ptrFromInt(0xBEEF))),
    );

    const reg = c.ra8_gpt(k_channel_valid);
    reg.?.*.GTST = c.k_ra8_gpt_status_overflow;
    c.ra8_gpt_dispatch_ovf(k_channel_valid);

    try std.testing.expectEqual(@as(u32, 1), s_gpt_cb_count);
    try std.testing.expectEqual(@as(u32, c.k_ra8_gpt_status_overflow), s_gpt_cb_last_mask);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrFromInt(0xBEEF)), s_gpt_cb_last_ctx);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTST);
}

test "gpt dispatch und + ccra + ccrb" {
    prepW35();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_attach_handler(k_channel_valid, stubGptCb, null));

    c.ra8_gpt_dispatch_und(k_channel_valid);
    c.ra8_gpt_dispatch_ccra(k_channel_valid);
    c.ra8_gpt_dispatch_ccrb(k_channel_valid);
    try std.testing.expectEqual(@as(u32, 3), s_gpt_cb_count);
}

test "gpt dispatch no handler" {
    prepW35();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_attach_handler(k_channel_valid, null, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_attach_handler(k_channel_middle, null, null));

    c.ra8_gpt_dispatch_ovf(k_channel_valid);
    c.ra8_gpt_dispatch_ovf(k_channel_bad);
    c.ra8_gpt_dispatch_ovf(k_channel_middle);
    try std.testing.expectEqual(@as(u32, 0), s_gpt_cb_count);
}

test "gpt attach bad channel" {
    prepW35();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_gpt_attach_handler(k_channel_bad, stubGptCb, null),
    );
}

test "gpt power transition" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_channel_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_enter_stop(k_channel_valid));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_exit_stop(k_channel_valid));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_gpt_enter_stop(k_channel_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_gpt_exit_stop(k_channel_bad));
}

test "gpt start_free_run on channel 7 writes CSTOP7 / CSTRT7, not bit 0" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_start_free_run(k_channel_middle, k_period));
    const reg = c.ra8_gpt(k_channel_middle);
    try std.testing.expectEqual(k_ch7_bit, reg.?.*.GTSTP);
    try std.testing.expectEqual(k_ch7_bit, reg.?.*.GTSTR);
}

test "gpt stop on channel 7 writes CSTOP7" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_stop(k_channel_middle));
    try std.testing.expectEqual(k_ch7_bit, c.ra8_gpt(k_channel_middle).?.*.GTSTP);
}

test "gpt init with auto_start on channel 7 writes CSTRT7" {
    c.ra8_fake_mmap_reset();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_channel_middle, &cfg));
    const reg = c.ra8_gpt(k_channel_middle);
    try std.testing.expectEqual(k_ch7_bit, reg.?.*.GTSTP);
    try std.testing.expectEqual(k_ch7_bit, reg.?.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_deinit(k_channel_middle));
    try std.testing.expectEqual(k_ch7_bit, reg.?.*.GTSTP);
}

test "gpt start refuses a channel init never configured" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_deinit(k_channel_middle));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_gpt_start(k_channel_middle));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_gpt(k_channel_middle).?.*.GTSTR);
}

test "gpt start resumes a configured channel and leaves its setup alone" {
    c.ra8_fake_mmap_reset();

    var cfg = makeGptCfg();
    cfg.auto_start = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_channel_middle, &cfg));

    const reg = c.ra8_gpt(k_channel_middle);
    reg.?.*.GTCNT = k_count;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_start(k_channel_middle));
    try std.testing.expectEqual(k_ch7_bit, reg.?.*.GTSTR);
    try std.testing.expectEqual(k_gtcr_cst, reg.?.*.GTCR & k_gtcr_cst);
    try std.testing.expectEqual(k_count, reg.?.*.GTCNT);
    try std.testing.expectEqual(k_period, reg.?.*.GTPR);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_deinit(k_channel_middle));
}

test "gpt start bad channel" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_gpt_start(k_channel_bad));
}
