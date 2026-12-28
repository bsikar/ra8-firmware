// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Deterministic host-side NimBLE NPL backend for wireless integration tests.

const std = @import("std");
const c = @import("wireless_api");

const k_sem_pump_limit: u32 = 64;
const k_max_callouts: usize = 32;
const k_sem_max: u16 = 0xFFFF;

var s_now_ticks: c.BleNplTime = 0;
var s_crit_nesting: u32 = 0;
var s_pump_cb: c.NimbleNplHostPumpFn = null;
var s_pump_ctx: ?*anyopaque = null;
var s_callouts: [k_max_callouts]?*c.struct_ble_npl_callout = @splat(null);
var s_callout_count: usize = 0;

pub export fn nimble_npl_host_set_pump(
    pump_cb: c.NimbleNplHostPumpFn,
    ctx: ?*anyopaque,
) callconv(.c) void {
    s_pump_cb = pump_cb;
    s_pump_ctx = ctx;
}

fn hostEventqInit(evq: ?*anyopaque) callconv(.c) void {
    ble_npl_eventq_init(@ptrCast(@alignCast(evq)));
}
fn hostEventqPut(evq: ?*anyopaque, ev: ?*anyopaque) callconv(.c) void {
    ble_npl_eventq_put(@ptrCast(@alignCast(evq)), @ptrCast(@alignCast(ev)));
}
fn hostEventqGet(evq: ?*anyopaque, tmo: u32) callconv(.c) ?*anyopaque {
    return @ptrCast(ble_npl_eventq_get(@ptrCast(@alignCast(evq)), tmo));
}
fn hostEventqIsEmpty(evq: ?*anyopaque) callconv(.c) bool {
    return ble_npl_eventq_is_empty(@ptrCast(@alignCast(evq)));
}
fn hostEventInit(ev: ?*anyopaque, fn_cb: ?*const anyopaque, arg: ?*anyopaque) callconv(.c) void {
    ble_npl_event_init(@ptrCast(@alignCast(ev)), @ptrCast(@alignCast(fn_cb)), arg);
}
fn hostEventRun(ev: ?*anyopaque) callconv(.c) void {
    ble_npl_event_run(@ptrCast(@alignCast(ev)));
}

pub export fn nimble_npl_host_reset() callconv(.c) void {
    s_now_ticks = 0;
    s_crit_nesting = 0;
    s_pump_cb = null;
    s_pump_ctx = null;
    s_callout_count = 0;
    s_callouts = @splat(null);
    c.ble_npl_set_ops(.{
        .eventq_init = hostEventqInit,
        .eventq_put = hostEventqPut,
        .eventq_get = hostEventqGet,
        .eventq_is_empty = hostEventqIsEmpty,
        .event_init = hostEventInit,
        .event_run = hostEventRun,
        .time_get = ble_npl_time_get,
        .hw_enter_critical = ble_npl_hw_enter_critical,
        .hw_exit_critical = ble_npl_hw_exit_critical,
    });
}

pub export fn nimble_npl_host_tick(delta_ms: u32) callconv(.c) void {
    s_now_ticks +%= @as(c.BleNplTime, delta_ms);
    for (s_callouts[0..s_callout_count]) |maybe_co| {
        const co = maybe_co orelse continue;
        if (!co.active) continue;
        const delta: c.BleNplStime = @bitCast(s_now_ticks -% co.ticks);
        if (delta >= 0) {
            co.active = false;
            if (co.evq) |evq| {
                ble_npl_eventq_put(evq, &co.ev);
            } else if (co.ev.@"fn") |cb| {
                cb(&co.ev);
            }
        }
    }
}

pub export fn ble_npl_os_started() callconv(.c) bool {
    return true;
}

pub export fn ble_npl_get_current_task_id() callconv(.c) ?*anyopaque {
    const Token = struct {
        var main_task_token: u8 = 0;
    };
    return @ptrCast(&Token.main_task_token);
}

pub export fn ble_npl_eventq_init(evq: ?*c.struct_ble_npl_eventq) callconv(.c) void {
    const q = evq orelse return;
    q.* = std.mem.zeroes(c.struct_ble_npl_eventq);
}

pub export fn ble_npl_eventq_get(
    evq: ?*c.struct_ble_npl_eventq,
    tmo: c.BleNplTime,
) callconv(.c) ?*c.struct_ble_npl_event {
    const q = evq orelse return null;
    if (q.count == 0 and tmo != 0) {
        if (s_pump_cb) |pump| {
            pump(s_pump_ctx);
        }
    }
    if (q.count == 0) {
        return null;
    }
    const cap: usize = @intCast(c.k_nimble_host_evq_cap);
    const ev = q.ring[q.head];
    q.ring[q.head] = null;
    q.head = @intCast((@as(usize, q.head) + 1) % cap);
    q.count -= 1;
    if (ev) |e| {
        e.*.queued = 0;
    }
    return ev;
}

pub export fn ble_npl_eventq_put(
    evq: ?*c.struct_ble_npl_eventq,
    ev: ?*c.struct_ble_npl_event,
) callconv(.c) void {
    const q = evq orelse return;
    const e = ev orelse return;
    if (e.queued != 0) return;
    const cap: usize = @intCast(c.k_nimble_host_evq_cap);
    if (q.count >= cap) return;
    q.ring[q.tail] = e;
    q.tail = @intCast((@as(usize, q.tail) + 1) % cap);
    q.count += 1;
    e.queued = 1;
}

pub export fn ble_npl_eventq_remove(
    evq: ?*c.struct_ble_npl_eventq,
    ev: ?*c.struct_ble_npl_event,
) callconv(.c) void {
    const q = evq orelse return;
    const target = ev orelse return;
    if (target.queued == 0) return;
    const n = q.count;
    for (0..n) |_| {
        const cur = ble_npl_eventq_get(q, 0);
        if (cur) |item| {
            if (item != target) {
                ble_npl_eventq_put(q, item);
            }
        }
    }
    target.queued = 0;
}

pub export fn ble_npl_event_init(
    ev: ?*c.struct_ble_npl_event,
    fn_cb: ?*const c.ble_npl_event_fn,
    arg: ?*anyopaque,
) callconv(.c) void {
    const e = ev orelse return;
    e.* = std.mem.zeroes(c.struct_ble_npl_event);
    e.@"fn" = fn_cb;
    e.arg = arg;
}

pub export fn ble_npl_event_is_queued(ev: ?*c.struct_ble_npl_event) callconv(.c) bool {
    const e = ev orelse return false;
    return e.queued != 0;
}

pub export fn ble_npl_event_get_arg(ev: ?*c.struct_ble_npl_event) callconv(.c) ?*anyopaque {
    const e = ev orelse return null;
    return e.arg;
}

pub export fn ble_npl_event_set_arg(
    ev: ?*c.struct_ble_npl_event,
    arg: ?*anyopaque,
) callconv(.c) void {
    const e = ev orelse return;
    e.arg = arg;
}

pub export fn ble_npl_eventq_is_empty(evq: ?*c.struct_ble_npl_eventq) callconv(.c) bool {
    const q = evq orelse return true;
    return q.count == 0;
}

pub export fn ble_npl_event_run(ev: ?*c.struct_ble_npl_event) callconv(.c) void {
    const e = ev orelse return;
    if (e.@"fn") |cb| {
        cb(e);
    }
}

pub export fn ble_npl_mutex_init(mu: ?*c.struct_ble_npl_mutex) callconv(.c) c.BleNplError {
    const m = mu orelse return c.BLE_NPL_INVALID_PARAM;
    m.depth = 0;
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_mutex_pend(
    mu: ?*c.struct_ble_npl_mutex,
    timeout: c.BleNplTime,
) callconv(.c) c.BleNplError {
    _ = timeout;
    const m = mu orelse return c.BLE_NPL_INVALID_PARAM;
    m.depth += 1;
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_mutex_release(mu: ?*c.struct_ble_npl_mutex) callconv(.c) c.BleNplError {
    const m = mu orelse return c.BLE_NPL_INVALID_PARAM;
    if (m.depth > 0) {
        m.depth -= 1;
    }
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_sem_init(
    sem: ?*c.struct_ble_npl_sem,
    tokens: u16,
) callconv(.c) c.BleNplError {
    const s = sem orelse return c.BLE_NPL_INVALID_PARAM;
    s.count = tokens;
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_sem_pend(
    sem: ?*c.struct_ble_npl_sem,
    timeout: c.BleNplTime,
) callconv(.c) c.BleNplError {
    const s = sem orelse return c.BLE_NPL_INVALID_PARAM;
    if (s.count == 0 and timeout > 0) {
        if (s_pump_cb) |pump| {
            var i: u32 = 0;
            while (i < k_sem_pump_limit and s.count == 0) : (i += 1) {
                pump(s_pump_ctx);
            }
        }
    }
    if (s.count == 0) {
        return c.BLE_NPL_TIMEOUT;
    }
    s.count -= 1;
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_sem_release(sem: ?*c.struct_ble_npl_sem) callconv(.c) c.BleNplError {
    const s = sem orelse return c.BLE_NPL_INVALID_PARAM;
    if (s.count < k_sem_max) {
        s.count += 1;
    }
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_sem_get_count(sem: ?*c.struct_ble_npl_sem) callconv(.c) u16 {
    const s = sem orelse return 0;
    return s.count;
}

pub export fn ble_npl_callout_init(
    co: ?*c.struct_ble_npl_callout,
    evq: ?*c.struct_ble_npl_eventq,
    ev_cb: ?*const c.ble_npl_event_fn,
    ev_arg: ?*anyopaque,
) callconv(.c) void {
    const callout = co orelse return;
    callout.* = std.mem.zeroes(c.struct_ble_npl_callout);
    callout.evq = evq;
    callout.ev.@"fn" = ev_cb;
    callout.ev.arg = ev_arg;

    var seen = false;
    for (s_callouts[0..s_callout_count]) |entry| {
        if (entry == callout) {
            seen = true;
            break;
        }
    }
    if (!seen and s_callout_count < k_max_callouts) {
        s_callouts[s_callout_count] = callout;
        s_callout_count += 1;
    }
}

pub export fn ble_npl_callout_reset(
    co: ?*c.struct_ble_npl_callout,
    ticks: c.BleNplTime,
) callconv(.c) c.BleNplError {
    const callout = co orelse return c.BLE_NPL_INVALID_PARAM;
    callout.ticks = s_now_ticks +% ticks;
    callout.active = true;
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_callout_stop(co: ?*c.struct_ble_npl_callout) callconv(.c) void {
    const callout = co orelse return;
    callout.active = false;
}

pub export fn ble_npl_callout_is_active(co: ?*c.struct_ble_npl_callout) callconv(.c) bool {
    const callout = co orelse return false;
    return callout.active;
}

pub export fn ble_npl_callout_get_ticks(co: ?*c.struct_ble_npl_callout) callconv(.c) c.BleNplTime {
    const callout = co orelse return 0;
    return callout.ticks;
}

pub export fn ble_npl_callout_remaining_ticks(
    co: ?*c.struct_ble_npl_callout,
    time: c.BleNplTime,
) callconv(.c) c.BleNplTime {
    const callout = co orelse return 0;
    const delta: c.BleNplStime = @bitCast(callout.ticks -% time);
    return if (delta > 0) @intCast(delta) else 0;
}

pub export fn ble_npl_callout_set_arg(
    co: ?*c.struct_ble_npl_callout,
    arg: ?*anyopaque,
) callconv(.c) void {
    const callout = co orelse return;
    callout.ev.arg = arg;
}

pub export fn ble_npl_time_get() callconv(.c) c.BleNplTime {
    return s_now_ticks;
}

pub export fn ble_npl_time_ms_to_ticks(
    ms: u32,
    out_ticks: ?*c.BleNplTime,
) callconv(.c) c.BleNplError {
    const out = out_ticks orelse return c.BLE_NPL_INVALID_PARAM;
    out.* = @as(c.BleNplTime, ms);
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_time_ticks_to_ms(
    ticks: c.BleNplTime,
    out_ms: ?*u32,
) callconv(.c) c.BleNplError {
    const out = out_ms orelse return c.BLE_NPL_INVALID_PARAM;
    out.* = @as(u32, ticks);
    return c.BLE_NPL_OK;
}

pub export fn ble_npl_time_ms_to_ticks32(ms: u32) callconv(.c) c.BleNplTime {
    return @as(c.BleNplTime, ms);
}

pub export fn ble_npl_time_ticks_to_ms32(ticks: c.BleNplTime) callconv(.c) u32 {
    return @as(u32, ticks);
}

pub export fn ble_npl_time_delay(ticks: c.BleNplTime) callconv(.c) void {
    nimble_npl_host_tick(@as(u32, ticks));
}

pub export fn ble_npl_hw_enter_critical() callconv(.c) u32 {
    const prev = s_crit_nesting;
    s_crit_nesting += 1;
    return prev;
}

pub export fn ble_npl_hw_exit_critical(ctx: u32) callconv(.c) void {
    s_crit_nesting = ctx;
}

pub export fn ble_npl_hw_is_in_critical() callconv(.c) bool {
    return s_crit_nesting > 0;
}
