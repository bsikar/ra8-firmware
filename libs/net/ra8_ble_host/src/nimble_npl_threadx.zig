//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NimBLE Native Porting Layer (NPL) mapping onto `fw_rtos` (`_tx_*` ABI).

const builtin = @import("builtin");
const std = @import("std");
const abi = @import("nimble_abi_types.zig");
const tx = @import("tx_types");

var s_critical_nesting: u32 = 0;

var s_mu_name: [6:0]tx.CHAR = "npl_mu".*;
var s_sem_name: [7:0]tx.CHAR = "npl_sem".*;
var s_evq_name: [7:0]tx.CHAR = "npl_evq".*;
var s_co_name: [6:0]tx.CHAR = "npl_co".*;

fn tmoToTx(tmo: abi.BleNplTime) tx.ULONG {
    if (tmo == abi.npl_time_forever) {
        return tx.TX_WAIT_FOREVER;
    }
    return @intCast(tmo);
}

fn criticalNestingPtr() *volatile u32 {
    return @ptrCast(&s_critical_nesting);
}

/// Report whether the `fw_rtos` scheduler has started.
pub fn ble_npl_os_started() callconv(.c) bool {
    return tx._tx_thread_identify() != null;
}

/// Return current `fw_rtos` thread pointer.
pub fn ble_npl_get_current_task_id() callconv(.c) ?*anyopaque {
    return @ptrCast(tx._tx_thread_identify());
}

/// Initialise an NPL mutex backed by `TX_MUTEX`.
pub fn ble_npl_mutex_init(mu_opt: ?*abi.BleNplMutex) callconv(.c) abi.BleNplError {
    const mu = mu_opt orelse return abi.npl_invalid_param;
    const st = tx._tx_mutex_create(&mu.handle, &s_mu_name, tx.TX_INHERIT);
    return if (st == tx.TX_SUCCESS) abi.npl_ok else abi.npl_error;
}

/// Pend on an NPL mutex with timeout.
pub fn ble_npl_mutex_pend(
    mu_opt: ?*abi.BleNplMutex,
    timeout: abi.BleNplTime,
) callconv(.c) abi.BleNplError {
    const mu = mu_opt orelse return abi.npl_invalid_param;
    const st = tx._tx_mutex_get(&mu.handle, tmoToTx(timeout));
    if (st == tx.TX_SUCCESS) return abi.npl_ok;
    return if (st == tx.TX_NOT_AVAILABLE) abi.npl_timeout else abi.npl_error;
}

/// Release an NPL mutex.
pub fn ble_npl_mutex_release(mu_opt: ?*abi.BleNplMutex) callconv(.c) abi.BleNplError {
    const mu = mu_opt orelse return abi.npl_invalid_param;
    const st = tx._tx_mutex_put(&mu.handle);
    return if (st == tx.TX_SUCCESS) abi.npl_ok else abi.npl_error;
}

/// Initialise an NPL counting semaphore.
pub fn ble_npl_sem_init(
    sem_opt: ?*abi.BleNplSem,
    tokens: u16,
) callconv(.c) abi.BleNplError {
    const sem = sem_opt orelse return abi.npl_invalid_param;
    const st = tx._tx_semaphore_create(&sem.handle, &s_sem_name, @as(tx.ULONG, @intCast(tokens)));
    return if (st == tx.TX_SUCCESS) abi.npl_ok else abi.npl_error;
}

/// Pend on an NPL semaphore with timeout.
pub fn ble_npl_sem_pend(
    sem_opt: ?*abi.BleNplSem,
    timeout: abi.BleNplTime,
) callconv(.c) abi.BleNplError {
    const sem = sem_opt orelse return abi.npl_invalid_param;
    const st = tx._tx_semaphore_get(&sem.handle, tmoToTx(timeout));
    if (st == tx.TX_SUCCESS) return abi.npl_ok;
    return if (st == tx.TX_NO_INSTANCE) abi.npl_timeout else abi.npl_error;
}

/// Release a token back into an NPL semaphore.
pub fn ble_npl_sem_release(sem_opt: ?*abi.BleNplSem) callconv(.c) abi.BleNplError {
    const sem = sem_opt orelse return abi.npl_invalid_param;
    const st = tx._tx_semaphore_put(&sem.handle);
    return if (st == tx.TX_SUCCESS) abi.npl_ok else abi.npl_error;
}

/// Read the current token count of an NPL semaphore.
pub fn ble_npl_sem_get_count(sem_opt: ?*abi.BleNplSem) callconv(.c) u16 {
    const sem = sem_opt orelse return 0;
    var current: tx.ULONG = 0;
    _ = tx._tx_semaphore_info_get(&sem.handle, null, &current, null, null, null);
    return @truncate(current);
}

/// Initialise an NPL event.
pub fn ble_npl_event_init(
    ev_opt: ?*abi.BleNplEvent,
    fn_cb: ?abi.BleNplEventFn,
    arg: ?*anyopaque,
) callconv(.c) void {
    const ev = ev_opt orelse return;
    ev.* = .{ .@"fn" = fn_cb, .arg = arg };
}

/// Initialise an NPL event queue backed by `TX_QUEUE`.
pub fn ble_npl_eventq_init(evq_opt: ?*abi.BleNplEventq) callconv(.c) void {
    const evq = evq_opt orelse return;
    evq.* = .{};
    _ = tx._tx_queue_create(
        &evq.q,
        &s_evq_name,
        tx.TX_1_ULONG,
        &evq.storage,
        @as(tx.ULONG, @intCast(@sizeOf(@TypeOf(evq.storage)))),
    );
}

/// Wait for and pop an event from an NPL event queue.
pub fn ble_npl_eventq_get(
    evq_opt: ?*abi.BleNplEventq,
    tmo: abi.BleNplTime,
) callconv(.c) ?*abi.BleNplEvent {
    const evq = evq_opt orelse return null;
    var slot: tx.ULONG = 0;
    if (tx._tx_queue_receive(&evq.q, &slot, tmoToTx(tmo)) != tx.TX_SUCCESS) {
        return null;
    }
    const ev: ?*abi.BleNplEvent = if (slot == 0) null else @ptrFromInt(@as(usize, @intCast(slot)));
    if (ev) |ev_ptr| {
        const sr = ble_npl_hw_enter_critical();
        ev_ptr.queued = 0;
        ble_npl_hw_exit_critical(sr);
    }
    return ev;
}

/// Post an event into an NPL event queue (idempotent while queued).
pub fn ble_npl_eventq_put(
    evq_opt: ?*abi.BleNplEventq,
    ev_opt: ?*abi.BleNplEvent,
) callconv(.c) void {
    const evq = evq_opt orelse return;
    const ev = ev_opt orelse return;
    const sr = ble_npl_hw_enter_critical();
    if (ev.queued == 0) {
        var slot: tx.ULONG = @intCast(@intFromPtr(ev));
        if (tx._tx_queue_send(&evq.q, &slot, tx.TX_NO_WAIT) == tx.TX_SUCCESS) {
            ev.queued = 1;
        }
    }
    ble_npl_hw_exit_critical(sr);
}

/// Remove a queued event from an NPL event queue via bounded queue rotation.
pub fn ble_npl_eventq_remove(
    evq_opt: ?*abi.BleNplEventq,
    ev_opt: ?*abi.BleNplEvent,
) callconv(.c) void {
    const evq = evq_opt orelse return;
    const ev = ev_opt orelse return;
    const sr = ble_npl_hw_enter_critical();
    if (ev.queued != 0) {
        var enqueued: tx.ULONG = 0;
        if (tx._tx_queue_info_get(&evq.q, null, &enqueued, null, null, null, null) == tx.TX_SUCCESS) {
            const max_depth: tx.ULONG = @intCast(abi.npl_eventq_depth);
            if (enqueued > max_depth) enqueued = max_depth;
            const target: tx.ULONG = @intCast(@intFromPtr(ev));
            var i: tx.ULONG = 0;
            while (i < enqueued) : (i += 1) {
                var slot: tx.ULONG = 0;
                if (tx._tx_queue_receive(&evq.q, &slot, tx.TX_NO_WAIT) != tx.TX_SUCCESS) break;
                if (slot != target) {
                    _ = tx._tx_queue_send(&evq.q, &slot, tx.TX_NO_WAIT);
                }
            }
        }
        ev.queued = 0;
    }
    ble_npl_hw_exit_critical(sr);
}

/// Invoke an NPL event callback.
pub fn ble_npl_event_run(ev_opt: ?*abi.BleNplEvent) callconv(.c) void {
    const ev = ev_opt orelse return;
    const cb = ev.@"fn" orelse return;
    cb(ev);
}

/// Test whether an event is queued.
pub fn ble_npl_event_is_queued(ev_opt: ?*const abi.BleNplEvent) callconv(.c) bool {
    const ev = ev_opt orelse return false;
    return ev.queued != 0;
}

/// Read the user argument pointer attached to an event.
pub fn ble_npl_event_get_arg(ev_opt: ?*const abi.BleNplEvent) callconv(.c) ?*anyopaque {
    const ev = ev_opt orelse return null;
    return ev.arg;
}

/// Replace the user argument pointer attached to an event.
pub fn ble_npl_event_set_arg(ev_opt: ?*abi.BleNplEvent, arg: ?*anyopaque) callconv(.c) void {
    const ev = ev_opt orelse return;
    ev.arg = arg;
}

/// Return true when an event queue is empty.
pub fn ble_npl_eventq_is_empty(evq_opt: ?*abi.BleNplEventq) callconv(.c) bool {
    const evq = evq_opt orelse return true;
    var enqueued: tx.ULONG = 0;
    if (tx._tx_queue_info_get(&evq.q, null, &enqueued, null, null, null, null) != tx.TX_SUCCESS) {
        return true;
    }
    return enqueued == 0;
}

fn internalCalloutTrampoline(arg: tx.ULONG) callconv(.c) void {
    if (arg == 0) return;
    const co: *abi.BleNplCallout = @ptrFromInt(@as(usize, @intCast(arg)));
    if (co.evq) |evq| {
        ble_npl_eventq_put(evq, &co.ev);
    } else if (co.ev.@"fn") |cb| {
        cb(&co.ev);
    }
}

/// Initialise a one-shot NPL callout backed by `TX_TIMER`.
pub fn ble_npl_callout_init(
    co_opt: ?*abi.BleNplCallout,
    evq: ?*abi.BleNplEventq,
    ev_cb: ?abi.BleNplEventFn,
    ev_arg: ?*anyopaque,
) callconv(.c) void {
    const co = co_opt orelse return;
    if (co.initialized != 0) {
        _ = tx._tx_timer_deactivate(&co.handle);
        _ = tx._tx_timer_delete(&co.handle);
    }
    co.* = .{};
    co.evq = evq;
    co.ev.@"fn" = ev_cb;
    co.ev.arg = ev_arg;
    if (tx._tx_timer_create(
        &co.handle,
        &s_co_name,
        internalCalloutTrampoline,
        @as(tx.ULONG, @intCast(@intFromPtr(co))),
        1,
        0,
        tx.TX_NO_ACTIVATE,
    ) == tx.TX_SUCCESS) {
        co.initialized = 1;
    }
}

/// Arm an NPL callout to expire after `ticks`.
pub fn ble_npl_callout_reset(
    co_opt: ?*abi.BleNplCallout,
    ticks_in: abi.BleNplTime,
) callconv(.c) abi.BleNplError {
    const co = co_opt orelse return abi.npl_invalid_param;
    co.ticks = ble_npl_time_get() +% ticks_in;
    const ticks: abi.BleNplTime = if (ticks_in == 0) 1 else ticks_in;
    _ = tx._tx_timer_deactivate(&co.handle);
    _ = tx._tx_timer_change(&co.handle, @as(tx.ULONG, @intCast(ticks)), 0);
    const st = tx._tx_timer_activate(&co.handle);
    return if (st == tx.TX_SUCCESS) abi.npl_ok else abi.npl_error;
}

/// Stop an armed NPL callout.
pub fn ble_npl_callout_stop(co_opt: ?*abi.BleNplCallout) callconv(.c) void {
    const co = co_opt orelse return;
    _ = tx._tx_timer_deactivate(&co.handle);
}

/// Return true if an NPL callout timer is currently active.
pub fn ble_npl_callout_is_active(co_opt: ?*abi.BleNplCallout) callconv(.c) bool {
    const co = co_opt orelse return false;
    var active: tx.UINT = 0;
    if (tx._tx_timer_info_get(&co.handle, null, &active, null, null, null) != tx.TX_SUCCESS) {
        return false;
    }
    return active != 0;
}

/// Return the deadline tick count recorded by the last `ble_npl_callout_reset`.
pub fn ble_npl_callout_get_ticks(co_opt: ?*abi.BleNplCallout) callconv(.c) abi.BleNplTime {
    const co = co_opt orelse return 0;
    return co.ticks;
}

/// Return remaining ticks until callout deadline, or 0 if expired.
pub fn ble_npl_callout_remaining_ticks(
    co_opt: ?*abi.BleNplCallout,
    time: abi.BleNplTime,
) callconv(.c) abi.BleNplTime {
    const co = co_opt orelse return 0;
    const delta: abi.BleNplStime = @bitCast(co.ticks -% time);
    return if (delta > 0) @bitCast(delta) else 0;
}

/// Replace the event user argument on an NPL callout.
pub fn ble_npl_callout_set_arg(co_opt: ?*abi.BleNplCallout, arg: ?*anyopaque) callconv(.c) void {
    const co = co_opt orelse return;
    co.ev.arg = arg;
}

/// Read the `fw_rtos` tick counter.
pub fn ble_npl_time_get() callconv(.c) abi.BleNplTime {
    return @intCast(tx._tx_time_get());
}

/// Convert milliseconds to NPL ticks (1000 Hz tick base).
pub fn ble_npl_time_ms_to_ticks(ms: u32, out_ticks_opt: ?*abi.BleNplTime) callconv(.c) abi.BleNplError {
    const out_ticks = out_ticks_opt orelse return abi.npl_invalid_param;
    out_ticks.* = @intCast(ms);
    return abi.npl_ok;
}

/// Convert NPL ticks to milliseconds (1000 Hz tick base).
pub fn ble_npl_time_ticks_to_ms(ticks: abi.BleNplTime, out_ms_opt: ?*u32) callconv(.c) abi.BleNplError {
    const out_ms = out_ms_opt orelse return abi.npl_invalid_param;
    out_ms.* = @intCast(ticks);
    return abi.npl_ok;
}

/// Convert milliseconds directly to 32-bit NPL ticks.
pub fn ble_npl_time_ms_to_ticks32(ms: u32) callconv(.c) abi.BleNplTime {
    return @intCast(ms);
}

/// Convert NPL ticks directly to 32-bit milliseconds.
pub fn ble_npl_time_ticks_to_ms32(ticks: abi.BleNplTime) callconv(.c) u32 {
    return @intCast(ticks);
}

/// Sleep for `ticks` `fw_rtos` timer ticks.
pub fn ble_npl_time_delay(ticks: abi.BleNplTime) callconv(.c) void {
    _ = tx._tx_thread_sleep(@as(tx.ULONG, @intCast(ticks)));
}

/// Enter a critical section and return the previous `fw_rtos` interrupt posture.
pub fn ble_npl_hw_enter_critical() callconv(.c) u32 {
    const prev = tx._tx_thread_interrupt_control(tx.TX_INT_DISABLE);
    const ptr = criticalNestingPtr();
    ptr.* = ptr.* +% 1;
    return @intCast(prev);
}

/// Exit a critical section, restoring `ctx`.
pub fn ble_npl_hw_exit_critical(ctx: u32) callconv(.c) void {
    const ptr = criticalNestingPtr();
    const cur = ptr.*;
    if (cur > 0) {
        ptr.* = cur - 1;
    }
    _ = tx._tx_thread_interrupt_control(@as(tx.UINT, @intCast(ctx)));
}

/// Return true if currently inside an NPL critical section.
pub fn ble_npl_hw_is_in_critical() callconv(.c) bool {
    return criticalNestingPtr().* > 0;
}

/// Pluggable NPL backend ops for host tests (`nimble_npl_host`) and unit tests.
/// On freestanding targets, defaults to the `fw_rtos` (`_tx_*`) implementations above.
pub const Ops = struct {
    eventq_init: ?*const fn (?*anyopaque) callconv(.c) void = null,
    eventq_put: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void = null,
    eventq_get: ?*const fn (?*anyopaque, u32) callconv(.c) ?*anyopaque = null,
    eventq_is_empty: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    event_init: ?*const fn (?*anyopaque, ?*const anyopaque, ?*anyopaque) callconv(.c) void = null,
    event_run: ?*const fn (?*anyopaque) callconv(.c) void = null,
    time_get: ?*const fn () callconv(.c) u32 = null,
    hw_enter_critical: ?*const fn () callconv(.c) u32 = null,
    hw_exit_critical: ?*const fn (u32) callconv(.c) void = null,
};

const is_freestanding = builtin.os.tag == .freestanding;

var active_ops: Ops = .{};

pub fn setOps(ops: Ops) void {
    active_ops = ops;
}

pub fn resetOps() void {
    active_ops = .{};
}

pub fn eventqInit(evq: ?*anyopaque) void {
    if (active_ops.eventq_init) |f| return f(evq);
    if (comptime is_freestanding) ble_npl_eventq_init(@ptrCast(@alignCast(evq)));
}

pub fn eventqPut(evq: ?*anyopaque, ev: ?*anyopaque) void {
    if (active_ops.eventq_put) |f| return f(evq, ev);
    if (comptime is_freestanding) ble_npl_eventq_put(@ptrCast(@alignCast(evq)), @ptrCast(@alignCast(ev)));
}

pub fn eventqGet(evq: ?*anyopaque, tmo: u32) ?*anyopaque {
    if (active_ops.eventq_get) |f| return f(evq, tmo);
    if (comptime is_freestanding) return @ptrCast(ble_npl_eventq_get(@ptrCast(@alignCast(evq)), tmo));
    return null;
}

pub fn eventqIsEmpty(evq: ?*anyopaque) bool {
    if (active_ops.eventq_is_empty) |f| return f(evq);
    if (comptime is_freestanding) return ble_npl_eventq_is_empty(@ptrCast(@alignCast(evq)));
    return true;
}

pub fn eventInit(ev: ?*anyopaque, fn_cb: ?*const anyopaque, arg: ?*anyopaque) void {
    if (active_ops.event_init) |f| return f(ev, fn_cb, arg);
    if (comptime is_freestanding) {
        const cb: ?abi.BleNplEventFn = if (fn_cb) |p| @ptrCast(@alignCast(p)) else null;
        ble_npl_event_init(@ptrCast(@alignCast(ev)), cb, arg);
    }
}

pub fn eventRun(ev: ?*anyopaque) void {
    if (active_ops.event_run) |f| return f(ev);
    if (comptime is_freestanding) ble_npl_event_run(@ptrCast(@alignCast(ev)));
}

pub fn timeGet() u32 {
    if (active_ops.time_get) |f| return f();
    if (comptime is_freestanding) return ble_npl_time_get();
    return 0;
}

pub fn enterCritical() u32 {
    if (active_ops.hw_enter_critical) |f| return f();
    if (comptime is_freestanding) return ble_npl_hw_enter_critical();
    return 0;
}

pub fn exitCritical(ctx: u32) void {
    if (active_ops.hw_exit_critical) |f| return f(ctx);
    if (comptime is_freestanding) ble_npl_hw_exit_critical(ctx);
}
