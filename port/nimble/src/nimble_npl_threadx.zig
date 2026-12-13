// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! NimBLE Native Porting Layer (NPL) mapping onto Eclipse ThreadX.

const std = @import("std");
const c = @import("c");

const tx_wait_forever: c.ULONG = 0xFFFFFFFF;

var s_critical_nesting: u32 = 0;

var s_mu_name = [_]c.CHAR{ 'n', 'p', 'l', '_', 'm', 'u', 0 };
var s_sem_name = [_]c.CHAR{ 'n', 'p', 'l', '_', 's', 'e', 'm', 0 };
var s_evq_name = [_]c.CHAR{ 'n', 'p', 'l', '_', 'e', 'v', 'q', 0 };
var s_co_name = [_]c.CHAR{ 'n', 'p', 'l', '_', 'c', 'o', 0 };

fn tmoToTx(tmo: c.ble_npl_time_t) c.ULONG {
    if (tmo == c.BLE_NPL_TIME_FOREVER) {
        return tx_wait_forever;
    }
    return @intCast(tmo);
}

fn criticalNestingPtr() *volatile u32 {
    return @ptrCast(&s_critical_nesting);
}

/// Report whether ThreadX scheduler has started.
pub export fn ble_npl_os_started() callconv(.c) bool {
    return c.tx_thread_identify() != null;
}

/// Return current ThreadX thread pointer.
pub export fn ble_npl_get_current_task_id() callconv(.c) ?*anyopaque {
    return @ptrCast(c.tx_thread_identify());
}

/// Initialise an NPL mutex backed by `TX_MUTEX`.
pub export fn ble_npl_mutex_init(mu_opt: ?*c.struct_ble_npl_mutex) callconv(.c) c.ble_npl_error_t {
    const mu = mu_opt orelse return c.BLE_NPL_INVALID_PARAM;
    const st = c.tx_mutex_create(&mu.handle, &s_mu_name, c.TX_INHERIT);
    return if (st == c.TX_SUCCESS) c.BLE_NPL_OK else c.BLE_NPL_ERROR;
}

/// Pend on an NPL mutex with timeout.
pub export fn ble_npl_mutex_pend(
    mu_opt: ?*c.struct_ble_npl_mutex,
    timeout: c.ble_npl_time_t,
) callconv(.c) c.ble_npl_error_t {
    const mu = mu_opt orelse return c.BLE_NPL_INVALID_PARAM;
    const st = c.tx_mutex_get(&mu.handle, tmoToTx(timeout));
    if (st == c.TX_SUCCESS) return c.BLE_NPL_OK;
    return if (st == c.TX_NOT_AVAILABLE) c.BLE_NPL_TIMEOUT else c.BLE_NPL_ERROR;
}

/// Release an NPL mutex.
pub export fn ble_npl_mutex_release(mu_opt: ?*c.struct_ble_npl_mutex) callconv(.c) c.ble_npl_error_t {
    const mu = mu_opt orelse return c.BLE_NPL_INVALID_PARAM;
    const st = c.tx_mutex_put(&mu.handle);
    return if (st == c.TX_SUCCESS) c.BLE_NPL_OK else c.BLE_NPL_ERROR;
}

/// Initialise an NPL counting semaphore.
pub export fn ble_npl_sem_init(
    sem_opt: ?*c.struct_ble_npl_sem,
    tokens: u16,
) callconv(.c) c.ble_npl_error_t {
    const sem = sem_opt orelse return c.BLE_NPL_INVALID_PARAM;
    const st = c.tx_semaphore_create(&sem.handle, &s_sem_name, @as(c.ULONG, @intCast(tokens)));
    return if (st == c.TX_SUCCESS) c.BLE_NPL_OK else c.BLE_NPL_ERROR;
}

/// Pend on an NPL semaphore with timeout.
pub export fn ble_npl_sem_pend(
    sem_opt: ?*c.struct_ble_npl_sem,
    timeout: c.ble_npl_time_t,
) callconv(.c) c.ble_npl_error_t {
    const sem = sem_opt orelse return c.BLE_NPL_INVALID_PARAM;
    const st = c.tx_semaphore_get(&sem.handle, tmoToTx(timeout));
    if (st == c.TX_SUCCESS) return c.BLE_NPL_OK;
    return if (st == c.TX_NO_INSTANCE) c.BLE_NPL_TIMEOUT else c.BLE_NPL_ERROR;
}

/// Release a token back into an NPL semaphore.
pub export fn ble_npl_sem_release(sem_opt: ?*c.struct_ble_npl_sem) callconv(.c) c.ble_npl_error_t {
    const sem = sem_opt orelse return c.BLE_NPL_INVALID_PARAM;
    const st = c.tx_semaphore_put(&sem.handle);
    return if (st == c.TX_SUCCESS) c.BLE_NPL_OK else c.BLE_NPL_ERROR;
}

/// Read the current token count of an NPL semaphore.
pub export fn ble_npl_sem_get_count(sem_opt: ?*c.struct_ble_npl_sem) callconv(.c) u16 {
    const sem = sem_opt orelse return 0;
    var current: c.ULONG = 0;
    _ = c.tx_semaphore_info_get(&sem.handle, null, &current, null, null, null);
    return @truncate(current);
}

/// Initialise an NPL event.
pub export fn ble_npl_event_init(
    ev_opt: ?*c.struct_ble_npl_event,
    fn_cb: ?*const fn (?*c.struct_ble_npl_event) callconv(.c) void,
    arg: ?*anyopaque,
) callconv(.c) void {
    const ev = ev_opt orelse return;
    ev.* = std.mem.zeroes(c.struct_ble_npl_event);
    ev.@"fn" = fn_cb;
    ev.arg = arg;
}

/// Initialise an NPL event queue backed by `TX_QUEUE`.
pub export fn ble_npl_eventq_init(evq_opt: ?*c.struct_ble_npl_eventq) callconv(.c) void {
    const evq = evq_opt orelse return;
    evq.* = std.mem.zeroes(c.struct_ble_npl_eventq);
    _ = c.tx_queue_create(
        &evq.q,
        &s_evq_name,
        c.TX_1_ULONG,
        &evq.storage,
        @as(c.ULONG, @intCast(@sizeOf(@TypeOf(evq.storage)))),
    );
}

/// Wait for and pop an event from an NPL event queue.
pub export fn ble_npl_eventq_get(
    evq_opt: ?*c.struct_ble_npl_eventq,
    tmo: c.ble_npl_time_t,
) callconv(.c) ?*c.struct_ble_npl_event {
    const evq = evq_opt orelse return null;
    var slot: c.ULONG = 0;
    if (c.tx_queue_receive(&evq.q, &slot, tmoToTx(tmo)) != c.TX_SUCCESS) {
        return null;
    }
    const ev: ?*c.struct_ble_npl_event = if (slot == 0) null else @ptrFromInt(@as(usize, @intCast(slot)));
    if (ev) |ev_ptr| {
        const sr = ble_npl_hw_enter_critical();
        ev_ptr.queued = 0;
        ble_npl_hw_exit_critical(sr);
    }
    return ev;
}

/// Post an event into an NPL event queue (idempotent while queued).
pub export fn ble_npl_eventq_put(
    evq_opt: ?*c.struct_ble_npl_eventq,
    ev_opt: ?*c.struct_ble_npl_event,
) callconv(.c) void {
    const evq = evq_opt orelse return;
    const ev = ev_opt orelse return;
    const sr = ble_npl_hw_enter_critical();
    if (ev.queued == 0) {
        var slot: c.ULONG = @intCast(@intFromPtr(ev));
        if (c.tx_queue_send(&evq.q, &slot, c.TX_NO_WAIT) == c.TX_SUCCESS) {
            ev.queued = 1;
        }
    }
    ble_npl_hw_exit_critical(sr);
}

/// Remove a queued event from an NPL event queue via bounded queue rotation.
pub export fn ble_npl_eventq_remove(
    evq_opt: ?*c.struct_ble_npl_eventq,
    ev_opt: ?*c.struct_ble_npl_event,
) callconv(.c) void {
    const evq = evq_opt orelse return;
    const ev = ev_opt orelse return;
    const sr = ble_npl_hw_enter_critical();
    if (ev.queued != 0) {
        var enqueued: c.ULONG = 0;
        if (c.tx_queue_info_get(&evq.q, null, &enqueued, null, null, null, null) == c.TX_SUCCESS) {
            const max_depth: c.ULONG = @intCast(c.k_ble_npl_threadx_eventq_depth);
            if (enqueued > max_depth) enqueued = max_depth;
            const target: c.ULONG = @intCast(@intFromPtr(ev));
            var i: c.ULONG = 0;
            while (i < enqueued) : (i += 1) {
                var slot: c.ULONG = 0;
                if (c.tx_queue_receive(&evq.q, &slot, c.TX_NO_WAIT) != c.TX_SUCCESS) break;
                if (slot != target) {
                    _ = c.tx_queue_send(&evq.q, &slot, c.TX_NO_WAIT);
                }
            }
        }
        ev.queued = 0;
    }
    ble_npl_hw_exit_critical(sr);
}

/// Invoke an NPL event callback.
pub export fn ble_npl_event_run(ev_opt: ?*c.struct_ble_npl_event) callconv(.c) void {
    const ev = ev_opt orelse return;
    const cb = ev.@"fn" orelse return;
    cb(ev);
}

/// Test whether an event is queued.
pub export fn ble_npl_event_is_queued(ev_opt: ?*c.struct_ble_npl_event) callconv(.c) bool {
    const ev = ev_opt orelse return false;
    return ev.queued != 0;
}

/// Read the user argument pointer attached to an event.
pub export fn ble_npl_event_get_arg(ev_opt: ?*c.struct_ble_npl_event) callconv(.c) ?*anyopaque {
    const ev = ev_opt orelse return null;
    return ev.arg;
}

/// Replace the user argument pointer attached to an event.
pub export fn ble_npl_event_set_arg(ev_opt: ?*c.struct_ble_npl_event, arg: ?*anyopaque) callconv(.c) void {
    const ev = ev_opt orelse return;
    ev.arg = arg;
}

/// Return true when an event queue is empty.
pub export fn ble_npl_eventq_is_empty(evq_opt: ?*c.struct_ble_npl_eventq) callconv(.c) bool {
    const evq = evq_opt orelse return true;
    var enqueued: c.ULONG = 0;
    if (c.tx_queue_info_get(&evq.q, null, &enqueued, null, null, null, null) != c.TX_SUCCESS) {
        return true;
    }
    return enqueued == 0;
}

fn internalCalloutTrampoline(arg: c.ULONG) callconv(.c) void {
    if (arg == 0) return;
    const co: *c.struct_ble_npl_callout = @ptrFromInt(@as(usize, @intCast(arg)));
    if (co.evq) |evq| {
        ble_npl_eventq_put(evq, &co.ev);
    } else if (co.ev.@"fn") |cb| {
        cb(&co.ev);
    }
}

/// Initialise a one-shot NPL callout backed by `TX_TIMER`.
pub export fn ble_npl_callout_init(
    co_opt: ?*c.struct_ble_npl_callout,
    evq: ?*c.struct_ble_npl_eventq,
    ev_cb: ?*const fn (?*c.struct_ble_npl_event) callconv(.c) void,
    ev_arg: ?*anyopaque,
) callconv(.c) void {
    const co = co_opt orelse return;
    if (co.initialized != 0) {
        _ = c.tx_timer_deactivate(&co.handle);
        _ = c.tx_timer_delete(&co.handle);
    }
    co.* = std.mem.zeroes(c.struct_ble_npl_callout);
    co.evq = evq;
    co.ev.@"fn" = ev_cb;
    co.ev.arg = ev_arg;
    if (c.tx_timer_create(
        &co.handle,
        &s_co_name,
        internalCalloutTrampoline,
        @as(c.ULONG, @intCast(@intFromPtr(co))),
        1,
        0,
        c.TX_NO_ACTIVATE,
    ) == c.TX_SUCCESS) {
        co.initialized = 1;
    }
}

/// Arm an NPL callout to expire after `ticks`.
pub export fn ble_npl_callout_reset(
    co_opt: ?*c.struct_ble_npl_callout,
    ticks_in: c.ble_npl_time_t,
) callconv(.c) c.ble_npl_error_t {
    const co = co_opt orelse return c.BLE_NPL_INVALID_PARAM;
    co.ticks = ble_npl_time_get() +% ticks_in;
    const ticks: c.ble_npl_time_t = if (ticks_in == 0) 1 else ticks_in;
    _ = c.tx_timer_deactivate(&co.handle);
    _ = c.tx_timer_change(&co.handle, @as(c.ULONG, @intCast(ticks)), 0);
    const st = c.tx_timer_activate(&co.handle);
    return if (st == c.TX_SUCCESS) c.BLE_NPL_OK else c.BLE_NPL_ERROR;
}

/// Stop an armed NPL callout.
pub export fn ble_npl_callout_stop(co_opt: ?*c.struct_ble_npl_callout) callconv(.c) void {
    const co = co_opt orelse return;
    _ = c.tx_timer_deactivate(&co.handle);
}

/// Return true if an NPL callout timer is currently active.
pub export fn ble_npl_callout_is_active(co_opt: ?*c.struct_ble_npl_callout) callconv(.c) bool {
    const co = co_opt orelse return false;
    var active: c.UINT = 0;
    if (c.tx_timer_info_get(&co.handle, null, &active, null, null, null) != c.TX_SUCCESS) {
        return false;
    }
    return active != 0;
}

/// Return the deadline tick count recorded by the last `ble_npl_callout_reset`.
pub export fn ble_npl_callout_get_ticks(co_opt: ?*c.struct_ble_npl_callout) callconv(.c) c.ble_npl_time_t {
    const co = co_opt orelse return 0;
    return co.ticks;
}

/// Return remaining ticks until callout deadline, or 0 if expired.
pub export fn ble_npl_callout_remaining_ticks(
    co_opt: ?*c.struct_ble_npl_callout,
    time: c.ble_npl_time_t,
) callconv(.c) c.ble_npl_time_t {
    const co = co_opt orelse return 0;
    const delta: c.ble_npl_stime_t = @bitCast(co.ticks -% time);
    return if (delta > 0) @bitCast(delta) else 0;
}

/// Replace the event user argument on an NPL callout.
pub export fn ble_npl_callout_set_arg(co_opt: ?*c.struct_ble_npl_callout, arg: ?*anyopaque) callconv(.c) void {
    const co = co_opt orelse return;
    co.ev.arg = arg;
}

/// Read the ThreadX tick counter.
pub export fn ble_npl_time_get() callconv(.c) c.ble_npl_time_t {
    return @intCast(c.tx_time_get());
}

/// Convert milliseconds to NPL ticks (1000 Hz tick base).
pub export fn ble_npl_time_ms_to_ticks(ms: u32, out_ticks_opt: ?*c.ble_npl_time_t) callconv(.c) c.ble_npl_error_t {
    const out_ticks = out_ticks_opt orelse return c.BLE_NPL_INVALID_PARAM;
    out_ticks.* = @intCast(ms);
    return c.BLE_NPL_OK;
}

/// Convert NPL ticks to milliseconds (1000 Hz tick base).
pub export fn ble_npl_time_ticks_to_ms(ticks: c.ble_npl_time_t, out_ms_opt: ?*u32) callconv(.c) c.ble_npl_error_t {
    const out_ms = out_ms_opt orelse return c.BLE_NPL_INVALID_PARAM;
    out_ms.* = @intCast(ticks);
    return c.BLE_NPL_OK;
}

/// Convert milliseconds directly to 32-bit NPL ticks.
pub export fn ble_npl_time_ms_to_ticks32(ms: u32) callconv(.c) c.ble_npl_time_t {
    return @intCast(ms);
}

/// Convert NPL ticks directly to 32-bit milliseconds.
pub export fn ble_npl_time_ticks_to_ms32(ticks: c.ble_npl_time_t) callconv(.c) u32 {
    return @intCast(ticks);
}

/// Sleep for `ticks` ThreadX timer ticks.
pub export fn ble_npl_time_delay(ticks: c.ble_npl_time_t) callconv(.c) void {
    _ = c.tx_thread_sleep(@as(c.ULONG, @intCast(ticks)));
}

/// Enter a critical section and return the previous ThreadX interrupt posture.
pub export fn ble_npl_hw_enter_critical() callconv(.c) u32 {
    const prev = c.tx_interrupt_control(c.TX_INT_DISABLE);
    const ptr = criticalNestingPtr();
    ptr.* = ptr.* +% 1;
    return @intCast(prev);
}

/// Exit a critical section, restoring `ctx`.
pub export fn ble_npl_hw_exit_critical(ctx: u32) callconv(.c) void {
    const ptr = criticalNestingPtr();
    const cur = ptr.*;
    if (cur > 0) {
        ptr.* = cur - 1;
    }
    _ = c.tx_interrupt_control(@as(c.UINT, @intCast(ctx)));
}

/// Return true if currently inside an NPL critical section.
pub export fn ble_npl_hw_is_in_critical() callconv(.c) bool {
    return criticalNestingPtr().* > 0;
}
