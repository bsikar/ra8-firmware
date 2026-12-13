//! Non-Secure target glue binding `er_lowpower` policy to NSC dual-core veneers.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const builtin = @import("builtin");
const lp_opts = @import("lp_options");
const t = @import("er_types");
const guard = @import("er_nsc_guard");

extern fn er_lowpower_init(ctx: *t.er_lp_ctx_t, cfg: *const t.er_lp_config_t) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_tick_inputs(ctx: *t.er_lp_ctx_t, sw1_down: bool, sw2_down: bool, dt_ms: u32, user_activity: bool, out_action: *t.er_lp_input_action_t) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_enter_hold(ctx: *t.er_lp_ctx_t, held_page: u32, fb_base: u32, fb_crc: u32, out_wake: *t.er_lp_wake_reason_t) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_request_handoff(ctx: *t.er_lp_ctx_t) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_is_enabled(ctx: *const t.er_lp_ctx_t) callconv(.c) bool;
extern fn er_lowpower_handoff_count(ctx: *const t.er_lp_ctx_t) callconv(.c) u32;

extern fn ra8_nsc_log_emit(tag: [*:0]const u8, msg: [*:0]const u8) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_dualcore_start_m33(base: usize, sp: usize) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_dualcore_park_m85(max_iters: u32, out_woken: *u32) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_dualcore_notify_cpu1() callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_wdt_refresh() callconv(.c) t.ra8_err_t;

const k_ns_syst_irq_en_msk: u32 = 0x0000_0003;
const k_ns_syst_countflag_msk: u32 = 1 << 16;
const k_ns_lp_sw2_hold_ms: u32 = 500;
const k_ns_lp_park_iters: u32 = 128;
const k_ns_lp_idle_ms: u32 = if (lp_opts.emu_soak) 120 else 2000;
const k_ns_lp_auto_polls: u32 = if (lp_opts.emu_soak) 24 else 0;

var s_ns_lp_ctx: t.er_lp_ctx_t = .{};
var s_ns_syst_csr_saved: u32 = 0;

pub export var g_ns_lp_handoffs: u32 = 0;
pub export var g_ns_lp_enabled: u32 = 0;
pub export var g_ns_lp_init_err: t.ra8_err_t = t.k_ra8_ok;

fn lpLogEmit(tag: [*:0]const u8, msg: [*:0]const u8) void {
    const g = guard.enter();
    _ = ra8_nsc_log_emit(tag, msg);
    guard.exit(g);
}

fn nsLpStartM33(base: usize, sp: usize) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_dualcore_start_m33(base, sp);
    guard.exit(g);
    return err;
}

fn nsLpParkM85(max_iters: u32, out_woken: *u32) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_dualcore_park_m85(max_iters, out_woken);
    guard.exit(g);
    return err;
}

fn nsLpNotifyCpu1() callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_dualcore_notify_cpu1();
    guard.exit(g);
    return err;
}

fn nsLpBeforePark() callconv(.c) void {
    const g = guard.enter();
    if (builtin.cpu.arch == .thumb and builtin.os.tag == .freestanding) {
        const syst_csr: *volatile u32 = @ptrFromInt(guard.syst_csr_addr);
        s_ns_syst_csr_saved = syst_csr.* | g;
        syst_csr.* = s_ns_syst_csr_saved & ~k_ns_syst_irq_en_msk;
        asm volatile (
            \\dsb
            \\isb
            ::: .{ .memory = true });
    }
    _ = ra8_nsc_wdt_refresh();
}

fn nsLpAfterWake() callconv(.c) void {
    _ = ra8_nsc_wdt_refresh();
    if (builtin.cpu.arch == .thumb and builtin.os.tag == .freestanding) {
        const syst_csr: *volatile u32 = @ptrFromInt(guard.syst_csr_addr);
        syst_csr.* = (s_ns_syst_csr_saved & ~k_ns_syst_countflag_msk) | k_ns_syst_irq_en_msk;
        asm volatile (
            \\dsb
            \\isb
            ::: .{ .memory = true });
    }
}

pub export fn er_lowpower_ns_setup(fb_base: u32) callconv(.c) void {
    const cfg = t.er_lp_config_t{
        .mailbox = @ptrFromInt(t.k_er_lp_mailbox_ns_addr),
        .ops = .{
            .start_m33 = nsLpStartM33,
            .park_m85 = nsLpParkM85,
            .notify_cpu1 = nsLpNotifyCpu1,
            .before_park = nsLpBeforePark,
            .after_wake = nsLpAfterWake,
        },
        .idle_threshold_ms = k_ns_lp_idle_ms,
        .sw2_toggle_hold_ms = k_ns_lp_sw2_hold_ms,
        .max_park_iters = k_ns_lp_park_iters,
        .auto_turn_polls = k_ns_lp_auto_polls,
        .initial_fb_base = fb_base,
        .start_enabled = true,
    };
    const err = er_lowpower_init(&s_ns_lp_ctx, &cfg);
    @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_lp_init_err)).* = err;
    @as(*volatile u32, @volatileCast(&g_ns_lp_enabled)).* = if (er_lowpower_is_enabled(&s_ns_lp_ctx)) 1 else 0;
    if (err == t.k_ra8_ok) {
        lpLogEmit("LP", "M33 secondary hold supervisor started");
    } else {
        lpLogEmit("LP", "M33 secondary start failed");
    }
}

pub export fn er_lowpower_ns_tick(
    sw1_down: bool,
    sw2_down: bool,
    dt_ms: u32,
    user_activity: bool,
    out_action_opt: ?*t.er_lp_input_action_t,
) callconv(.c) void {
    const out_action = out_action_opt orelse return;
    out_action.* = .none;
    _ = er_lowpower_tick_inputs(&s_ns_lp_ctx, sw1_down, sw2_down, dt_ms, user_activity, out_action);
    if (out_action.* == .toggled) {
        const en: u32 = if (er_lowpower_is_enabled(&s_ns_lp_ctx)) 1 else 0;
        @as(*volatile u32, @volatileCast(&g_ns_lp_enabled)).* = en;
        lpLogEmit("LP", if (en != 0) "Low-power hold toggled ON" else "Low-power hold toggled OFF");
    }
}

pub export fn er_lowpower_ns_handle_hold(
    held_page: u32,
    fb_base: u32,
    fb_crc: u32,
    out_wake_opt: ?*t.er_lp_wake_reason_t,
) callconv(.c) t.ra8_err_t {
    const out_wake = out_wake_opt orelse return t.k_ra8_err_null_ptr;
    out_wake.* = .none;
    lpLogEmit("LP", "Entering M33 hold (M85 HOCO stop + WFI)");
    const err = er_lowpower_enter_hold(&s_ns_lp_ctx, held_page, fb_base, fb_crc, out_wake);
    @as(*volatile u32, @volatileCast(&g_ns_lp_handoffs)).* = er_lowpower_handoff_count(&s_ns_lp_ctx);
    @as(*volatile u32, @volatileCast(&g_ns_lp_enabled)).* = if (er_lowpower_is_enabled(&s_ns_lp_ctx)) 1 else 0;
    if (err != t.k_ra8_ok) {
        lpLogEmit("LP", "M85 park error");
        return err;
    }
    if (out_wake.* == .toggle) {
        lpLogEmit("LP", "M33 SW2 wake -> low-power OFF");
    }
    return t.k_ra8_ok;
}

pub export fn er_lowpower_ns_request_handoff() callconv(.c) t.ra8_err_t {
    return er_lowpower_request_handoff(&s_ns_lp_ctx);
}

pub export fn er_lowpower_ns_is_enabled() callconv(.c) bool {
    return er_lowpower_is_enabled(&s_ns_lp_ctx);
}
