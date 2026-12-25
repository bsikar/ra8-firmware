// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_ereader_lowpower.c`.

const std = @import("std");
const er = @import("er_types");
const lp = @import("er_lowpower");

const LpSim = struct {
    mbox: er.er_lp_mailbox_t = std.mem.zeroes(er.er_lp_mailbox_t),
    start_calls: u32 = 0,
    park_calls: u32 = 0,
    notify_calls: u32 = 0,
    before_park_calls: u32 = 0,
    after_wake_calls: u32 = 0,
    next_start_err: er.ra8_err_t = 0,
    next_park_err: er.ra8_err_t = 0,
    stamp_ready_on_start: bool = false,
    scripted_wake: er.er_lp_wake_reason_t = er.k_er_lp_wake_none,
};

var s_sim: LpSim = .{};

fn mockStartM33(mram_base: usize, stack_top: usize) callconv(.c) er.ra8_err_t {
    s_sim.start_calls += 1;
    if (mram_base != er.k_er_lp_cpu1_mram_base or stack_top != er.k_er_lp_cpu1_stack_top) {
        return er.k_ra8_err_invalid_arg;
    }
    if (s_sim.next_start_err != er.k_ra8_ok) {
        return s_sim.next_start_err;
    }
    if (s_sim.stamp_ready_on_start) {
        s_sim.mbox.m33_sig = er.k_er_lp_m33_ready_sig;
    }
    return er.k_ra8_ok;
}

fn mockParkM85(_: u32, out_woken: *u32) callconv(.c) er.ra8_err_t {
    s_sim.park_calls += 1;
    if (s_sim.next_park_err != er.k_ra8_ok) {
        return s_sim.next_park_err;
    }
    if (s_sim.scripted_wake != er.k_er_lp_wake_none) {
        s_sim.mbox.wake_reason = @backingInt(s_sim.scripted_wake);
        s_sim.mbox.turn_req += 1;
        s_sim.mbox.m33_heartbeat += 5;
        out_woken.* = 1;
    } else {
        out_woken.* = 0;
    }
    return er.k_ra8_ok;
}

fn mockNotifyCpu1() callconv(.c) er.ra8_err_t {
    s_sim.notify_calls += 1;
    return er.k_ra8_ok;
}

fn mockBeforePark() callconv(.c) void {
    s_sim.before_park_calls += 1;
}

fn mockAfterWake() callconv(.c) void {
    s_sim.after_wake_calls += 1;
}

fn defaultCfg(start_enabled: bool) er.er_lp_config_t {
    return .{
        .mailbox = &s_sim.mbox,
        .ops = .{
            .start_m33 = mockStartM33,
            .park_m85 = mockParkM85,
            .notify_cpu1 = mockNotifyCpu1,
            .before_park = mockBeforePark,
            .after_wake = mockAfterWake,
        },
        .idle_threshold_ms = 100,
        .sw2_toggle_hold_ms = 500,
        .max_park_iters = 16,
        .auto_turn_polls = 0,
        .initial_fb_base = 0x68000000,
        .start_enabled = start_enabled,
    };
}

fn resetSim(stamp_ready: bool) void {
    s_sim = .{
        .next_start_err = er.k_ra8_ok,
        .next_park_err = er.k_ra8_ok,
        .stamp_ready_on_start = stamp_ready,
        .scripted_wake = er.k_er_lp_wake_next_page,
    };
}

test "er_lowpower: init and guards" {
    var ctx: er.er_lp_ctx_t = .{};
    var act: er.er_lp_input_action_t = er.k_er_lp_action_none;
    var wk: er.er_lp_wake_reason_t = er.k_er_lp_wake_none;

    resetSim(true);
    try std.testing.expect(!lp.er_lowpower_is_enabled(null));
    try std.testing.expectEqual(er.k_er_lp_state_uninit, lp.er_lowpower_state(null));
    try std.testing.expectEqual(@as(u32, 0), lp.er_lowpower_handoff_count(null));
    try std.testing.expectEqual(er.k_ra8_err_not_initialized, lp.er_lowpower_set_enabled(&ctx, true));
    try std.testing.expectEqual(er.k_ra8_err_not_initialized, lp.er_lowpower_toggle(&ctx, null));
    try std.testing.expectEqual(er.k_ra8_err_not_initialized, lp.er_lowpower_request_handoff(&ctx));
    try std.testing.expectEqual(
        er.k_ra8_err_not_initialized,
        lp.er_lowpower_tick_inputs(&ctx, false, false, 16, false, &act),
    );
    try std.testing.expectEqual(
        er.k_ra8_err_not_initialized,
        lp.er_lowpower_enter_hold(&ctx, 1, 0x68000000, 0x1234, &wk),
    );

    var cfg = defaultCfg(true);
    try std.testing.expectEqual(er.k_ra8_err_null_ptr, lp.er_lowpower_init(null, &cfg));
    try std.testing.expectEqual(er.k_ra8_err_null_ptr, lp.er_lowpower_init(&ctx, null));
    cfg.max_park_iters = 0;
    try std.testing.expectEqual(er.k_ra8_err_invalid_arg, lp.er_lowpower_init(&ctx, &cfg));
    cfg.max_park_iters = 16;

    s_sim.next_start_err = er.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(er.k_ra8_err_hw_timeout, lp.er_lowpower_init(&ctx, &cfg));
    try std.testing.expectEqual(er.k_er_lp_state_uninit, lp.er_lowpower_state(&ctx));
}

test "er_lowpower: SW2 short vs long and idle handoff" {
    resetSim(true);
    var ctx: er.er_lp_ctx_t = .{};
    const cfg = defaultCfg(true);
    var act: er.er_lp_input_action_t = er.k_er_lp_action_none;

    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_init(&ctx, &cfg));
    try std.testing.expectEqual(er.k_er_lp_mailbox_magic, s_sim.mbox.magic);
    try std.testing.expect(lp.er_lowpower_is_enabled(&ctx));

    // Short SW2 press (< 500ms) followed by release emits sw2_short and preserves enabled.
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, true, 100, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_none, act);
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, false, 16, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_sw2_short, act);
    try std.testing.expect(lp.er_lowpower_is_enabled(&ctx));

    // Long SW2 hold (>= 500ms) toggles LP off immediately and suppresses short on release.
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, true, 250, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_none, act);
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, true, 260, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_toggled, act);
    try std.testing.expect(!lp.er_lowpower_is_enabled(&ctx));
    try std.testing.expectEqual(er.k_er_lp_state_disabled, lp.er_lowpower_state(&ctx));
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, false, 16, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_none, act);

    // Explicit handoff fails while disabled, works after toggle back ON.
    try std.testing.expectEqual(er.k_ra8_err_not_supported, lp.er_lowpower_request_handoff(&ctx));
    var now_on: bool = false;
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_toggle(&ctx, &now_on));
    try std.testing.expect(now_on);

    // Activity resets idle timer; 50ms + 50ms idle reaches 100ms threshold -> enter_hold.
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, true, false, 60, true, &act));
    try std.testing.expectEqual(er.k_er_lp_action_none, act);
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, false, 50, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_none, act);
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, false, 50, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_enter_hold, act);
}

test "er_lowpower: repeated handoffs and M33 toggle" {
    resetSim(false); // Start before M33 stamps m33_sig.
    var ctx: er.er_lp_ctx_t = .{};
    const cfg = defaultCfg(true);
    var wk: er.er_lp_wake_reason_t = er.k_er_lp_wake_none;

    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_init(&ctx, &cfg));
    try std.testing.expectEqual(
        er.k_ra8_err_not_initialized,
        lp.er_lowpower_enter_hold(&ctx, 0, 0x68000000, 0x1111, &wk),
    );

    s_sim.mbox.m33_sig = er.k_er_lp_m33_ready_sig;
    var page: u32 = 0;
    while (page < 4) : (page += 1) {
        try std.testing.expectEqual(
            er.k_ra8_ok,
            lp.er_lowpower_enter_hold(&ctx, page, 0x68000000 + (page * 4), 0xA000 + page, &wk),
        );
        try std.testing.expectEqual(er.k_er_lp_wake_next_page, wk);
        try std.testing.expectEqual(s_sim.mbox.turn_req, s_sim.mbox.turn_ack);
        try std.testing.expectEqual(page, s_sim.mbox.held_page);
        try std.testing.expect(lp.er_lowpower_is_enabled(&ctx));
    }
    try std.testing.expectEqual(@as(u32, 4), lp.er_lowpower_handoff_count(&ctx));
    try std.testing.expectEqual(@as(u32, 4), s_sim.before_park_calls);
    try std.testing.expectEqual(@as(u32, 4), s_sim.after_wake_calls);

    // M33 waking with wake_toggle disables low-power mode cleanly.
    s_sim.scripted_wake = er.k_er_lp_wake_toggle;
    try std.testing.expectEqual(
        er.k_ra8_ok,
        lp.er_lowpower_enter_hold(&ctx, 4, 0x68000000, 0xA004, &wk),
    );
    try std.testing.expectEqual(er.k_er_lp_wake_toggle, wk);
    try std.testing.expect(!lp.er_lowpower_is_enabled(&ctx));
    try std.testing.expectEqual(er.k_er_lp_state_disabled, lp.er_lowpower_state(&ctx));
    try std.testing.expectEqual(@backingInt(er.k_er_lp_status_disabled), s_sim.mbox.status);
    try std.testing.expectEqual(
        er.k_ra8_err_not_supported,
        lp.er_lowpower_enter_hold(&ctx, 4, 0x68000000, 0xA004, &wk),
    );
}

test "er_lowpower: screen-off idle handoff request and wake" {
    resetSim(true);
    var ctx: er.er_lp_ctx_t = .{};
    const cfg = defaultCfg(true);
    var act: er.er_lp_input_action_t = er.k_er_lp_action_none;
    var wk: er.er_lp_wake_reason_t = er.k_er_lp_wake_none;

    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_init(&ctx, &cfg));
    try std.testing.expect(lp.er_lowpower_is_enabled(&ctx));

    // Calling request_handoff directly triggers enter_hold on the very next tick.
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_request_handoff(&ctx));
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, false, 16, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_enter_hold, act);

    // Enter hold and verify clean wake by M33.
    try std.testing.expectEqual(
        er.k_ra8_ok,
        lp.er_lowpower_enter_hold(&ctx, 2, 0x68000000, 0xBEEF, &wk),
    );
    try std.testing.expectEqual(er.k_er_lp_wake_next_page, wk);
    try std.testing.expectEqual(@as(u32, 1), lp.er_lowpower_handoff_count(&ctx));

    // Request handoff, but cancel it via touch/user activity before enter_hold runs.
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_request_handoff(&ctx));
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, false, 16, true, &act));
    try std.testing.expectEqual(er.k_er_lp_action_none, act);

    // Next tick without activity must not enter hold because handoff was cancelled and idle < threshold.
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, false, false, 16, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_none, act);

    // Request handoff, but cancel it via button down (SW1).
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_request_handoff(&ctx));
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx, true, false, 16, false, &act));
    try std.testing.expectEqual(er.k_er_lp_action_none, act);

    // Disable low-power mode and verify request_handoff is rejected.
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_set_enabled(&ctx, false));
    try std.testing.expect(!lp.er_lowpower_is_enabled(&ctx));
    try std.testing.expectEqual(er.k_ra8_err_not_supported, lp.er_lowpower_request_handoff(&ctx));
}

test "er_lowpower: null mailbox and null park_m85 fail closed without mutating state" {
    resetSim(true);
    var ctx: er.er_lp_ctx_t = .{};
    const cfg = defaultCfg(true);
    var act: er.er_lp_input_action_t = er.k_er_lp_action_none;
    var wk: er.er_lp_wake_reason_t = er.k_er_lp_wake_none;

    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_init(&ctx, &cfg));

    // Null park_m85 must fail before mutating mailbox/state or running before_park.
    const before_park_calls = s_sim.before_park_calls;
    ctx.ops.park_m85 = null;
    try std.testing.expectEqual(
        er.k_ra8_err_null_ptr,
        lp.er_lowpower_enter_hold(&ctx, 1, 0x68000000, 0x1234, &wk),
    );
    try std.testing.expectEqual(er.er_lp_state_t.active, lp.er_lowpower_state(&ctx));
    try std.testing.expectEqual(before_park_calls, s_sim.before_park_calls);

    // Null mailbox during tick_inputs must return not_initialized rather than panic.
    ctx.mailbox = null;
    try std.testing.expectEqual(
        er.k_ra8_err_not_initialized,
        lp.er_lowpower_tick_inputs(&ctx, false, false, 16, false, &act),
    );

    // idle_ms saturates instead of wrapping when M33 is not ready.
    resetSim(false);
    var ctx2: er.er_lp_ctx_t = .{};
    const cfg2 = defaultCfg(true);
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_init(&ctx2, &cfg2));
    ctx2.idle_ms = std.math.maxInt(u32) - 5;
    try std.testing.expectEqual(er.k_ra8_ok, lp.er_lowpower_tick_inputs(&ctx2, false, false, 100, false, &act));
    try std.testing.expectEqual(std.math.maxInt(u32), ctx2.idle_ms);
}
