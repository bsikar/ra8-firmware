//! Non-Secure M85 low-power coordinator for e-reader M33 page-hold handoff.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const t = @import("er_types");

const k_er_lp_max_park_iters_cap: u32 = 4096;
const k_er_lp_max_dt_ms: u32 = 60000;

fn checkInitState(ctx: *const t.er_lp_ctx_t) bool {
    const s = @backingInt(ctx.state);
    return s >= @backingInt(t.er_lp_state_t.active) and s <= @backingInt(t.er_lp_state_t.disabled);
}

fn syncStatus(ctx: *t.er_lp_ctx_t) void {
    const mbox = ctx.mailbox orelse return;
    mbox.status = if (ctx.enabled) @backingInt(t.er_lp_mbox_status_t.turning) else @backingInt(t.er_lp_mbox_status_t.disabled);
    if (ctx.ops.notify_cpu1) |notify| {
        _ = notify();
    }
}

fn finishWake(ctx: *t.er_lp_ctx_t, mbox: *volatile t.er_lp_mailbox_t, woken: u32) t.er_lp_wake_reason_t {
    var wake: t.er_lp_wake_reason_t = .none;

    const req = mbox.turn_req;
    if (woken != 0 or req != mbox.turn_ack) {
        const raw = mbox.wake_reason;
        wake = if (raw >= @backingInt(t.er_lp_wake_reason_t.next_page) and raw <= @backingInt(t.er_lp_wake_reason_t.auto_test))
            @fromBackingInt(@intCast(raw))
        else
            .next_page;
        mbox.turn_ack = req;
        if (wake == .toggle) {
            ctx.enabled = false;
        }
    }

    ctx.last_wake = wake;
    ctx.idle_ms = 0;
    ctx.handoff_requested = false;
    ctx.handoff_count +%= 1;
    ctx.state = if (ctx.enabled) .active else .disabled;
    mbox.status = if (ctx.enabled) @backingInt(t.er_lp_mbox_status_t.turning) else @backingInt(t.er_lp_mbox_status_t.disabled);
    return wake;
}

pub export fn er_lowpower_init(
    ctx_opt: ?*t.er_lp_ctx_t,
    cfg_opt: ?*const t.er_lp_config_t,
) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse return t.k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return t.k_ra8_err_null_ptr;
    const mbox = cfg.mailbox orelse return t.k_ra8_err_null_ptr;
    const start_m33 = cfg.ops.start_m33 orelse return t.k_ra8_err_null_ptr;
    _ = cfg.ops.park_m85 orelse return t.k_ra8_err_null_ptr;
    const notify_cpu1 = cfg.ops.notify_cpu1 orelse return t.k_ra8_err_null_ptr;

    if (cfg.max_park_iters < 1 or cfg.max_park_iters > k_er_lp_max_park_iters_cap) {
        return t.k_ra8_err_invalid_arg;
    }
    if (cfg.sw2_toggle_hold_ms < 1 or cfg.sw2_toggle_hold_ms > k_er_lp_max_dt_ms) {
        return t.k_ra8_err_invalid_arg;
    }

    ctx.* = .{
        .mailbox = mbox,
        .ops = cfg.ops,
        .idle_threshold_ms = cfg.idle_threshold_ms,
        .sw2_toggle_hold_ms = cfg.sw2_toggle_hold_ms,
        .max_park_iters = cfg.max_park_iters,
        .enabled = cfg.start_enabled,
        .state = if (cfg.start_enabled) .active else .disabled,
    };

    const err = start_m33(t.k_er_lp_cpu1_mram_base, t.k_er_lp_cpu1_stack_top);
    if (err != t.k_ra8_ok) {
        ctx.state = .uninit;
        return err;
    }

    mbox.fb_base = cfg.initial_fb_base;
    mbox.fb_crc = 0;
    mbox.held_page = 0;
    mbox.turn_req = 0;
    mbox.turn_ack = 0;
    mbox.wake_reason = @backingInt(t.er_lp_wake_reason_t.none);
    mbox.auto_turn_polls = cfg.auto_turn_polls;
    mbox.status = if (cfg.start_enabled) @backingInt(t.er_lp_mbox_status_t.booting) else @backingInt(t.er_lp_mbox_status_t.disabled);
    mbox.magic = t.k_er_lp_mailbox_magic;
    _ = notify_cpu1();
    return t.k_ra8_ok;
}

pub export fn er_lowpower_set_enabled(ctx_opt: ?*t.er_lp_ctx_t, enabled: bool) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse return t.k_ra8_err_null_ptr;
    if (!checkInitState(ctx)) return t.k_ra8_err_not_initialized;

    ctx.enabled = enabled;
    ctx.idle_ms = 0;
    ctx.handoff_requested = false;
    ctx.state = if (enabled) .active else .disabled;
    syncStatus(ctx);
    return t.k_ra8_ok;
}

pub export fn er_lowpower_toggle(ctx_opt: ?*t.er_lp_ctx_t, out_enabled: ?*bool) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse return t.k_ra8_err_null_ptr;
    if (!checkInitState(ctx)) return t.k_ra8_err_not_initialized;

    const next = !ctx.enabled;
    const err = er_lowpower_set_enabled(ctx, next);
    if (err == t.k_ra8_ok) {
        if (out_enabled) |out| out.* = next;
    }
    return err;
}

pub export fn er_lowpower_request_handoff(ctx_opt: ?*t.er_lp_ctx_t) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse return t.k_ra8_err_null_ptr;
    if (!checkInitState(ctx)) return t.k_ra8_err_not_initialized;
    if (!ctx.enabled) return t.k_ra8_err_not_supported;
    ctx.handoff_requested = true;
    return t.k_ra8_ok;
}

pub export fn er_lowpower_tick_inputs(
    ctx_opt: ?*t.er_lp_ctx_t,
    sw1_down: bool,
    sw2_down: bool,
    dt_ms: u32,
    user_activity: bool,
    out_action_opt: ?*t.er_lp_input_action_t,
) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse return t.k_ra8_err_null_ptr;
    const out_action = out_action_opt orelse return t.k_ra8_err_null_ptr;
    if (!checkInitState(ctx)) return t.k_ra8_err_not_initialized;
    if (dt_ms < 1 or dt_ms > k_er_lp_max_dt_ms) return t.k_ra8_err_invalid_arg;

    out_action.* = .none;

    if (sw2_down) {
        ctx.idle_ms = 0;
        ctx.sw2_hold_ms +|= dt_ms;
        if (!ctx.sw2_toggle_latched and ctx.sw2_hold_ms >= ctx.sw2_toggle_hold_ms) {
            ctx.sw2_toggle_latched = true;
            ctx.prev_sw2_down = true;
            _ = er_lowpower_toggle(ctx, null);
            out_action.* = .toggled;
            return t.k_ra8_ok;
        }
        ctx.prev_sw2_down = true;
        return t.k_ra8_ok;
    }

    if (ctx.prev_sw2_down) {
        const emit_short = !ctx.sw2_toggle_latched;
        ctx.prev_sw2_down = false;
        ctx.sw2_hold_ms = 0;
        ctx.sw2_toggle_latched = false;
        ctx.idle_ms = 0;
        if (emit_short) {
            out_action.* = .sw2_short;
            return t.k_ra8_ok;
        }
    }

    if (sw1_down or user_activity) {
        ctx.idle_ms = 0;
        ctx.handoff_requested = false;
        return t.k_ra8_ok;
    }

    if (!ctx.enabled) return t.k_ra8_ok;

    if (ctx.idle_threshold_ms > 0) {
        ctx.idle_ms +|= dt_ms;
    }
    const mbox = ctx.mailbox orelse return t.k_ra8_err_not_initialized;
    const due = ctx.handoff_requested or (ctx.idle_threshold_ms > 0 and ctx.idle_ms >= ctx.idle_threshold_ms);
    if (due and mbox.m33_sig == t.k_er_lp_m33_ready_sig) {
        out_action.* = .enter_hold;
    }
    return t.k_ra8_ok;
}

pub export fn er_lowpower_enter_hold(
    ctx_opt: ?*t.er_lp_ctx_t,
    held_page: u32,
    fb_base: u32,
    fb_crc: u32,
    out_wake_opt: ?*t.er_lp_wake_reason_t,
) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse return t.k_ra8_err_null_ptr;
    const out_wake = out_wake_opt orelse return t.k_ra8_err_null_ptr;
    if (!checkInitState(ctx)) return t.k_ra8_err_not_initialized;

    out_wake.* = .none;
    if (!ctx.enabled) return t.k_ra8_err_not_supported;
    const mbox = ctx.mailbox orelse return t.k_ra8_err_not_initialized;
    if (mbox.m33_sig != t.k_er_lp_m33_ready_sig) return t.k_ra8_err_not_initialized;
    const park_m85 = ctx.ops.park_m85 orelse return t.k_ra8_err_null_ptr;

    mbox.held_page = held_page;
    mbox.fb_base = fb_base;
    mbox.fb_crc = fb_crc;
    mbox.wake_reason = @backingInt(t.er_lp_wake_reason_t.none);
    mbox.status = @backingInt(t.er_lp_mbox_status_t.holding);
    ctx.state = .holding;
    if (ctx.ops.notify_cpu1) |notify| {
        _ = notify();
    }

    if (ctx.ops.before_park) |bp| bp();
    var woken: u32 = 0;
    const err = park_m85(ctx.max_park_iters, &woken);
    if (ctx.ops.after_wake) |aw| aw();

    out_wake.* = finishWake(ctx, mbox, woken);
    return err;
}

pub export fn er_lowpower_is_enabled(ctx_opt: ?*const t.er_lp_ctx_t) callconv(.c) bool {
    const ctx = ctx_opt orelse return false;
    if (ctx.state == .uninit) return false;
    return ctx.enabled;
}

pub export fn er_lowpower_state(ctx_opt: ?*const t.er_lp_ctx_t) callconv(.c) t.er_lp_state_t {
    const ctx = ctx_opt orelse return .uninit;
    return ctx.state;
}

pub export fn er_lowpower_handoff_count(ctx_opt: ?*const t.er_lp_ctx_t) callconv(.c) u32 {
    const ctx = ctx_opt orelse return 0;
    return ctx.handoff_count;
}
