// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Deterministic host-side NimBLE NPL backend for wireless integration tests.

const std = @import("std");
const ble_host = @import("ra8_ble_host");

pub const BleNplTime = u32;
pub const BleNplStime = i32;
pub const nimble_host_evq_cap: u16 = 64;

pub const BleNplError = c_uint;
pub const BLE_NPL_OK: BleNplError = 0;
pub const BLE_NPL_INVALID_PARAM: BleNplError = 3;
pub const BLE_NPL_TIMEOUT: BleNplError = 6;

pub const BleNplEventFn = fn (?*Event) callconv(.c) void;
pub const PumpFn = ?*const fn (?*anyopaque) void;

pub const Event = extern struct {
    queued: u8 = 0,
    @"fn": ?*const BleNplEventFn = null,
    arg: ?*anyopaque = null,
};

pub const Eventq = extern struct {
    ring: [nimble_host_evq_cap]?*Event = @splat(null),
    head: u16 = 0,
    tail: u16 = 0,
    count: u16 = 0,
};

pub const Callout = extern struct {
    evq: ?*Eventq = null,
    ev: Event = .{},
    ticks: BleNplTime = 0,
    active: bool = false,
};

pub const Mutex = extern struct {
    depth: u32 = 0,
};

pub const Sem = extern struct {
    count: u16 = 0,
};

const sem_pump_limit: u32 = 64;
const max_callouts: usize = 32;
const sem_max: u16 = 0xFFFF;

var now_ticks: BleNplTime = 0;
var crit_nesting: u32 = 0;
var test_pump_cb: PumpFn = null;
var pump_ctx: ?*anyopaque = null;
var callouts: [max_callouts]?*Callout = @splat(null);
var callout_count: usize = 0;

pub fn nimble_npl_host_set_pump(
    pump_cb: PumpFn,
    ctx: ?*anyopaque,
) void {
    test_pump_cb = pump_cb;
    pump_ctx = ctx;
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

pub fn nimble_npl_host_reset() void {
    now_ticks = 0;
    crit_nesting = 0;
    test_pump_cb = null;
    pump_ctx = null;
    callout_count = 0;
    callouts = @splat(null);
    ble_host.npl.setOps(.{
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

pub fn nimble_npl_host_tick(delta_ms: u32) void {
    now_ticks +%= @as(BleNplTime, delta_ms);
    for (callouts[0..callout_count]) |maybe_co| {
        const co = maybe_co orelse continue;
        if (!co.active) continue;
        const delta: BleNplStime = @bitCast(now_ticks -% co.ticks);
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

pub fn ble_npl_os_started() bool {
    return true;
}

pub fn ble_npl_get_current_task_id() ?*anyopaque {
    const Token = struct {
        var main_task_token: u8 = 0;
    };
    return @ptrCast(&Token.main_task_token);
}

pub fn ble_npl_eventq_init(evq: ?*Eventq) void {
    const q = evq orelse return;
    q.* = Eventq{};
}

pub fn ble_npl_eventq_get(
    evq: ?*Eventq,
    tmo: BleNplTime,
) ?*Event {
    const q = evq orelse return null;
    if (q.count == 0 and tmo != 0) {
        if (test_pump_cb) |pump| {
            pump(pump_ctx);
        }
    }
    if (q.count == 0) {
        return null;
    }
    const cap: usize = @intCast(nimble_host_evq_cap);
    const ev = q.ring[q.head];
    q.ring[q.head] = null;
    q.head = @intCast((@as(usize, q.head) + 1) % cap);
    q.count -= 1;
    if (ev) |e| {
        e.*.queued = 0;
    }
    return ev;
}

pub fn ble_npl_eventq_put(
    evq: ?*Eventq,
    ev: ?*Event,
) void {
    const q = evq orelse return;
    const e = ev orelse return;
    if (e.queued != 0) return;
    const cap: usize = @intCast(nimble_host_evq_cap);
    if (q.count >= cap) return;
    q.ring[q.tail] = e;
    q.tail = @intCast((@as(usize, q.tail) + 1) % cap);
    q.count += 1;
    e.queued = 1;
}

pub fn ble_npl_eventq_remove(
    evq: ?*Eventq,
    ev: ?*Event,
) void {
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

pub fn ble_npl_event_init(
    ev: ?*Event,
    fn_cb: ?*const BleNplEventFn,
    arg: ?*anyopaque,
) void {
    const e = ev orelse return;
    e.* = Event{};
    e.@"fn" = fn_cb;
    e.arg = arg;
}

pub fn ble_npl_event_is_queued(ev: ?*Event) bool {
    const e = ev orelse return false;
    return e.queued != 0;
}

pub fn ble_npl_event_get_arg(ev: ?*Event) ?*anyopaque {
    const e = ev orelse return null;
    return e.arg;
}

pub fn ble_npl_event_set_arg(
    ev: ?*Event,
    arg: ?*anyopaque,
) void {
    const e = ev orelse return;
    e.arg = arg;
}

pub fn ble_npl_eventq_is_empty(evq: ?*Eventq) bool {
    const q = evq orelse return true;
    return q.count == 0;
}

pub fn ble_npl_event_run(ev: ?*Event) void {
    const e = ev orelse return;
    if (e.@"fn") |cb| {
        cb(e);
    }
}

pub fn ble_npl_mutex_init(mu: ?*Mutex) BleNplError {
    const m = mu orelse return BLE_NPL_INVALID_PARAM;
    m.depth = 0;
    return BLE_NPL_OK;
}

pub fn ble_npl_mutex_pend(
    mu: ?*Mutex,
    timeout: BleNplTime,
) BleNplError {
    _ = timeout;
    const m = mu orelse return BLE_NPL_INVALID_PARAM;
    m.depth += 1;
    return BLE_NPL_OK;
}

pub fn ble_npl_mutex_release(mu: ?*Mutex) BleNplError {
    const m = mu orelse return BLE_NPL_INVALID_PARAM;
    if (m.depth > 0) {
        m.depth -= 1;
    }
    return BLE_NPL_OK;
}

pub fn ble_npl_sem_init(
    sem: ?*Sem,
    tokens: u16,
) BleNplError {
    const s = sem orelse return BLE_NPL_INVALID_PARAM;
    s.count = tokens;
    return BLE_NPL_OK;
}

pub fn ble_npl_sem_pend(
    sem: ?*Sem,
    timeout: BleNplTime,
) BleNplError {
    const s = sem orelse return BLE_NPL_INVALID_PARAM;
    if (s.count == 0 and timeout > 0) {
        if (test_pump_cb) |pump| {
            var i: u32 = 0;
            while (i < sem_pump_limit and s.count == 0) : (i += 1) {
                pump(pump_ctx);
            }
        }
    }
    if (s.count == 0) {
        return BLE_NPL_TIMEOUT;
    }
    s.count -= 1;
    return BLE_NPL_OK;
}

pub fn ble_npl_sem_release(sem: ?*Sem) BleNplError {
    const s = sem orelse return BLE_NPL_INVALID_PARAM;
    if (s.count < sem_max) {
        s.count += 1;
    }
    return BLE_NPL_OK;
}

pub fn ble_npl_sem_get_count(sem: ?*Sem) u16 {
    const s = sem orelse return 0;
    return s.count;
}

pub fn ble_npl_callout_init(
    co: ?*Callout,
    evq: ?*Eventq,
    ev_cb: ?*const BleNplEventFn,
    ev_arg: ?*anyopaque,
) void {
    const callout = co orelse return;
    callout.* = Callout{};
    callout.evq = evq;
    callout.ev.@"fn" = ev_cb;
    callout.ev.arg = ev_arg;

    var seen = false;
    for (callouts[0..callout_count]) |entry| {
        if (entry == callout) {
            seen = true;
            break;
        }
    }
    if (!seen and callout_count < max_callouts) {
        callouts[callout_count] = callout;
        callout_count += 1;
    }
}

pub fn ble_npl_callout_reset(
    co: ?*Callout,
    ticks: BleNplTime,
) BleNplError {
    const callout = co orelse return BLE_NPL_INVALID_PARAM;
    callout.ticks = now_ticks +% ticks;
    callout.active = true;
    return BLE_NPL_OK;
}

pub fn ble_npl_callout_stop(co: ?*Callout) void {
    const callout = co orelse return;
    callout.active = false;
}

pub fn ble_npl_callout_is_active(co: ?*Callout) bool {
    const callout = co orelse return false;
    return callout.active;
}

pub fn ble_npl_callout_get_ticks(co: ?*Callout) BleNplTime {
    const callout = co orelse return 0;
    return callout.ticks;
}

pub fn ble_npl_callout_remaining_ticks(
    co: ?*Callout,
    time: BleNplTime,
) BleNplTime {
    const callout = co orelse return 0;
    const delta: BleNplStime = @bitCast(callout.ticks -% time);
    return if (delta > 0) @intCast(delta) else 0;
}

pub fn ble_npl_callout_set_arg(
    co: ?*Callout,
    arg: ?*anyopaque,
) void {
    const callout = co orelse return;
    callout.ev.arg = arg;
}

pub fn ble_npl_time_get() callconv(.c) BleNplTime {
    return now_ticks;
}

pub fn ble_npl_time_ms_to_ticks(
    ms: u32,
    out_ticks: ?*BleNplTime,
) BleNplError {
    const out = out_ticks orelse return BLE_NPL_INVALID_PARAM;
    out.* = @as(BleNplTime, ms);
    return BLE_NPL_OK;
}

pub fn ble_npl_time_ticks_to_ms(
    ticks: BleNplTime,
    out_ms: ?*u32,
) BleNplError {
    const out = out_ms orelse return BLE_NPL_INVALID_PARAM;
    out.* = @as(u32, ticks);
    return BLE_NPL_OK;
}

pub fn ble_npl_time_ms_to_ticks32(ms: u32) BleNplTime {
    return @as(BleNplTime, ms);
}

pub fn ble_npl_time_ticks_to_ms32(ticks: BleNplTime) u32 {
    return @as(u32, ticks);
}

pub fn ble_npl_time_delay(ticks: BleNplTime) void {
    nimble_npl_host_tick(@as(u32, ticks));
}

pub fn ble_npl_hw_enter_critical() callconv(.c) u32 {
    const prev = crit_nesting;
    crit_nesting += 1;
    return prev;
}

pub fn ble_npl_hw_exit_critical(ctx: u32) callconv(.c) void {
    crit_nesting = ctx;
}

pub fn ble_npl_hw_is_in_critical() bool {
    return crit_nesting > 0;
}
