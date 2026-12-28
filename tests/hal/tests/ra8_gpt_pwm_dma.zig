//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DMA, runtime-PWM, and three-phase tests for ra8_gpt.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const dma_ch_unset: u8 = 0xFF;
const fail_second_mstp_wait: u32 = 1;
const fail_third_mstp_wait: u32 = 2;

const probe_gtcnt: u32 = 0xDEADC0DE;

const channel_valid: u8 = 0;
const channel_bad: u8 = 14;
const period_val: u32 = 0xCAFEBABE;
const duty_a_val: u32 = 0x00010000;
const duty_b_val: u32 = 0x00008000;

const t2_period: u32 = 0x0000FFFF;
const t2_duty_u: u32 = 0x00001000;
const t2_duty_v: u32 = 0x00002000;
const t2_duty_w: u32 = 0x00003000;
const t2_dt_rise: u32 = 0x00000100;
const t2_dt_fall: u32 = 0x00000200;
const t2_period_2: u32 = 0x00007777;
const t2_duty_huge: u32 = 0xFFFFFFFF;
const t2_gtdtcr_tde: u32 = 0x00000001;
const t2_oae_mask: u32 = 0x00000100;
const t2_obe_mask: u32 = 0x01000000;
const t2_oadflt: u32 = 0x00000040;
const t2_active_high_a: u32 = 0x00000009;
const t2_active_low_a: u32 = 0x00000006;
const t2_oadf_drive_low: u32 = 0x00000400;

const t2_ch_u: u8 = 0;
const t2_ch_v: u8 = 1;
const t2_ch_w: u8 = 2;
const t2_ch_bad: u8 = 200;

var gpt_dma_done: i32 = 0;

fn stubGptDmaDone(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    gpt_dma_done += 1;
}

fn prepW35() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn makeGptCfg() ht.Ra8GptCfg {
    return .{
        .mode = ht.ra8_gpt_mode_saw_pwm,
        .prescaler = ht.ra8_gpt_ps_div_4,
        .period = period_val,
        .duty_a = duty_a_val,
        .duty_b = duty_b_val,
        .auto_start = true,
    };
}

fn makeThreePhaseCfg() ht.Ra8GptThreePhaseCfg {
    return .{
        .channels = .{ t2_ch_u, t2_ch_v, t2_ch_w },
        .mode = ht.ra8_gpt_mode_triangle_pwm,
        .prescaler = ht.ra8_gpt_ps_div_1,
        .period_counts = t2_period,
        .initial_duty_u = t2_duty_u,
        .initial_duty_v = t2_duty_v,
        .initial_duty_w = t2_duty_w,
    };
}

test "ra8_gpt_write_dma: periods stream into GTPR" {
    prepW35();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    const periods = [_]u32{ 0x11111111, 0x22222222, 0x33333333 };
    var dch: u8 = dma_ch_unset;
    gpt_dma_done = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_write_dma(
            channel_valid,
            &periods,
            @intCast(periods.len),
            stubGptDmaDone,
            null,
            &dch,
        ),
    );
    try std.testing.expect(dch < 8);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_memcpy(dch));
    const reg = soc.gpt.ra8_gpt(channel_valid);
    try std.testing.expectEqual(@as(u32, 0x33333333), reg.?.*.GTPR);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_complete(dch));
    try std.testing.expectEqual(@as(i32, 1), gpt_dma_done);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_release(dch));
}

test "ra8_gpt_read_dma: GTCNT streams into out_counts" {
    prepW35();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    const reg = soc.gpt.ra8_gpt(channel_valid);
    reg.?.*.GTCNT = probe_gtcnt;

    var out: [2]u32 = @splat(0);
    var dch: u8 = dma_ch_unset;
    gpt_dma_done = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_read_dma(
            channel_valid,
            &out,
            @intCast(out.len),
            stubGptDmaDone,
            null,
            &dch,
        ),
    );
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_memcpy(dch));
    try std.testing.expectEqual(probe_gtcnt, out[0]);
    try std.testing.expectEqual(probe_gtcnt, out[1]);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_dma_complete(dch));
    try std.testing.expectEqual(@as(i32, 1), gpt_dma_done);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_release(dch));
}

test "ra8_gpt_{write,read}_dma: arg validation" {
    prepW35();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    var dch: u8 = 0;
    const periods = [_]u32{0x1};
    var counts: [1]u32 = @splat(0);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_write_dma(0, null, 1, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_write_dma(0, &periods, 1, null, null, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_read_dma(0, null, 1, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_read_dma(0, &counts, 1, null, null, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_gpt_write_dma(99, &periods, 1, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_gpt_read_dma(99, &counts, 1, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_gpt_write_dma(0, &periods, 0, null, null, &dch));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_gpt_read_dma(0, &counts, 0, null, null, &dch));
}

test "gpt period_set buffers GTPBR" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_period_set(channel_valid, t2_period_2));
    const reg = soc.gpt.ra8_gpt(channel_valid);
    try std.testing.expectEqual(t2_period_2, reg.?.*.GTPBR);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_period_set(t2_ch_bad, 0));
}

test "gpt duty_cycle_set routes to GTCCRC/GTCCRE + asserts GTBER" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_duty_cycle_set(channel_valid, ht.ra8_gpt_pin_a, t2_duty_u));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_duty_cycle_set(channel_valid, ht.ra8_gpt_pin_b, t2_duty_v));

    const reg = soc.gpt.ra8_gpt(channel_valid);
    try std.testing.expectEqual(t2_duty_u, reg.?.*.GTCCR[2]);
    try std.testing.expectEqual(t2_duty_v, reg.?.*.GTCCR[3]);
    try std.testing.expect((reg.?.*.GTBER & 0x00010000) != 0);
    try std.testing.expect((reg.?.*.GTBER & 0x00040000) != 0);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_duty_cycle_set(channel_valid, @as(ht.Ra8GptPwmPin, 9), 0),
    );
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_duty_cycle_set(t2_ch_bad, ht.ra8_gpt_pin_a, 0));
}

test "gpt counter_set writes GTCNT when stopped" {
    prepW35();

    var cfg = makeGptCfg();
    cfg.auto_start = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    const reg = soc.gpt.ra8_gpt(channel_valid);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_counter_set(channel_valid, 0xCAFE0000));
    try std.testing.expectEqual(@as(u32, 0xCAFE0000), reg.?.*.GTCNT);

    reg.?.*.GTCR |= 0x00000001;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_gpt_counter_set(channel_valid, 0xDEADBEEF));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_counter_set(t2_ch_bad, 0));
}

test "gpt pwm_pin_configure pin A active-high + output enable + POEG" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    const pin_cfg: ht.Ra8GptPwmPinCfg = .{
        .output_enable = true,
        .polarity = ht.ra8_gpt_pol_active_high,
        .stop_level = ht.ra8_gpt_stop_high,
        .disable_on_fault = ht.ra8_gpt_disable_drive_low,
    };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_pwm_pin_configure(channel_valid, ht.ra8_gpt_pin_a, &pin_cfg),
    );

    const reg = soc.gpt.ra8_gpt(channel_valid);
    try std.testing.expectEqual(t2_active_high_a, reg.?.*.GTIOR & 0x0000001F);
    try std.testing.expect((reg.?.*.GTIOR & t2_oae_mask) != 0);
    try std.testing.expect((reg.?.*.GTIOR & t2_oadflt) != 0);
    try std.testing.expect((reg.?.*.GTIOR & t2_oadf_drive_low) != 0);
}

test "gpt pwm_pin_configure pin B active-low + disabled output" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    const pin_cfg: ht.Ra8GptPwmPinCfg = .{
        .output_enable = false,
        .polarity = ht.ra8_gpt_pol_active_low,
        .stop_level = ht.ra8_gpt_stop_low,
        .disable_on_fault = ht.ra8_gpt_disable_none,
    };
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_pwm_pin_configure(channel_valid, ht.ra8_gpt_pin_b, &pin_cfg),
    );

    const reg = soc.gpt.ra8_gpt(channel_valid);
    try std.testing.expectEqual(t2_active_low_a << 16, reg.?.*.GTIOR & 0x001F0000);
    try std.testing.expect((reg.?.*.GTIOR & t2_obe_mask) == 0);

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_gpt_pwm_pin_configure(channel_valid, ht.ra8_gpt_pin_a, null),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_pwm_pin_configure(channel_valid, @as(ht.Ra8GptPwmPin, 5), &pin_cfg),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_gpt_pwm_pin_configure(t2_ch_bad, ht.ra8_gpt_pin_a, &pin_cfg),
    );
}

test "gpt dead_time_set programs GTDVU/GTDVD/GTDTCR" {
    prepW35();

    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_dead_time_set(channel_valid, t2_dt_rise, t2_dt_fall),
    );
    const reg = soc.gpt.ra8_gpt(channel_valid);
    try std.testing.expectEqual(t2_dt_rise, reg.?.*.GTDVU);
    try std.testing.expectEqual(t2_dt_fall, reg.?.*.GTDVD);
    try std.testing.expectEqual(t2_gtdtcr_tde, reg.?.*.GTDTCR);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_dead_time_set(channel_valid, 0, 0));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTDTCR);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_dead_time_set(t2_ch_bad, 0, 0));
}

test "gpt three_phase_open arms U/V/W via single GTSTR" {
    prepW35();

    const cfg = makeThreePhaseCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_three_phase_open(&cfg));

    const u_reg = soc.gpt.ra8_gpt(t2_ch_u);
    const expected_mask: u32 = (@as(u32, 1) << t2_ch_u) | (@as(u32, 1) << t2_ch_v) | (@as(u32, 1) << t2_ch_w);
    try std.testing.expectEqual(expected_mask, u_reg.?.*.GTSTR);
    for (0..ht.ra8_gpt_three_phase_count) |i| {
        const reg = soc.gpt.ra8_gpt(cfg.channels[i]);
        try std.testing.expectEqual(t2_period, reg.?.*.GTPR);
    }

    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_gpt_three_phase_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_three_phase_close());
}

test "gpt three_phase_open rolls back V/W MSTP failures" {
    const cfg = makeThreePhaseCfg();
    var ref: u8 = dma_ch_unset;

    prepW35();
    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_mmio_fail_nth_wait(&soc.mstp.ra8_mstp().*.MSTPCRE, fail_second_mstp_wait),
    );
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_gpt_three_phase_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_gpt0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_gpt1, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);

    prepW35();
    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_mmio_fail_nth_wait(&soc.mstp.ra8_mstp().*.MSTPCRE, fail_third_mstp_wait),
    );
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_gpt_three_phase_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_gpt0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_gpt1, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_gpt2, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);

    prepW35();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_three_phase_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_three_phase_close());
}

test "gpt three_phase_set_duty writes GTCCRC/E on all 3 channels" {
    prepW35();

    const cfg = makeThreePhaseCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_three_phase_open(&cfg));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_three_phase_set_duty(t2_duty_u + 1, t2_duty_v + 1, t2_duty_w + 1),
    );

    const u_reg = soc.gpt.ra8_gpt(t2_ch_u);
    const v_reg = soc.gpt.ra8_gpt(t2_ch_v);
    const w_reg = soc.gpt.ra8_gpt(t2_ch_w);
    try std.testing.expectEqual(t2_duty_u + 1, u_reg.?.*.GTCCR[2]);
    try std.testing.expectEqual(t2_duty_u + 1, u_reg.?.*.GTCCR[3]);
    try std.testing.expectEqual(t2_duty_v + 1, v_reg.?.*.GTCCR[2]);
    try std.testing.expectEqual(t2_duty_w + 1, w_reg.?.*.GTCCR[2]);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_three_phase_set_duty(t2_duty_huge, 0, 0),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_three_phase_close());
}

test "gpt three_phase_close issues a single GTSTP and tears down" {
    prepW35();

    const cfg = makeThreePhaseCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_three_phase_open(&cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_three_phase_close());

    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_gpt_three_phase_close());
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_gpt_three_phase_set_duty(0, 0, 0));
}

test "gpt three_phase_open / set_duty arg validation" {
    prepW35();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_gpt_three_phase_open(null));

    var cfg = makeThreePhaseCfg();
    cfg.channels[1] = t2_ch_bad;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_gpt_three_phase_open(&cfg));

    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_gpt_three_phase_set_duty(0, 0, 0));
}

test "gpt write_dma MC/DC: channel>=cnt || count==0" {
    prepW35();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_init());
    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));

    const periods = [_]u32{0xAAAAAAAA};
    var dch: u8 = dma_ch_unset;

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_gpt_write_dma(channel_valid, &periods, 1, null, null, &dch),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_dma_release(dch));

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_write_dma(99, &periods, 1, null, null, &dch),
    );

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_gpt_write_dma(channel_valid, &periods, 0, null, null, &dch),
    );
}

test "gpt dead_time_set MC/DC: rising!=0 || falling!=0" {
    prepW35();
    const cfg = makeGptCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_init(channel_valid, &cfg));
    const reg = soc.gpt.ra8_gpt(channel_valid);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_dead_time_set(channel_valid, 0, 0));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.GTDTCR);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_dead_time_set(channel_valid, t2_dt_rise, 0));
    try std.testing.expectEqual(t2_gtdtcr_tde, reg.?.*.GTDTCR);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_gpt_dead_time_set(channel_valid, 0, t2_dt_fall));
    try std.testing.expectEqual(t2_gtdtcr_tde, reg.?.*.GTDTCR);
}
