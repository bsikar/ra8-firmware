//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Thread, sleep, timer, extended clock, and fixed-table orchestration for esp-hosted.

const std = @import("std");
const abi = @import("esp_hosted_types");
const tx = @import("esp_hosted_tx");

const rtos_tag: [*:0]const u8 = "ESPH_RTOS";
const ms_per_tick: u32 = 1;
const us_per_ms: u32 = 1000;
const ms_per_sec: u32 = 1000;
const hz_per_mhz: u32 = 1000000;
const spin_cycles_per_iter: u32 = 4;
const spin_iters_max: u32 = 250000;
const delay_iters_max: u32 = 1000000;
const default_cpu_hz: u32 = 1000000000;
const thread_stack_bytes: usize = 5120;
const name_max: usize = 16;
const max_threads: usize = abi.k_ra8_esp_hosted_max_threads;
const max_timers: usize = abi.k_ra8_esp_hosted_max_timers;

const ThreadEntryFn = *const fn (?*const anyopaque) callconv(.c) void;
const TimerCbFn = *const fn (?*anyopaque) callconv(.c) void;

const ThreadSlot = struct {
    cb: tx.TxThread = .{},
    entry: ?ThreadEntryFn = null,
    arg: ?*anyopaque = null,
    name: [name_max - 1:0]tx.CHAR = @splat(0),
};

const TimerSlot = struct {
    cb: tx.TxTimer = .{},
    cb_fn: ?TimerCbFn = null,
    arg: ?*anyopaque = null,
    name: [name_max - 1:0]tx.CHAR = @splat(0),
};

const RtosState = struct {
    threads: [max_threads]ThreadSlot = @splat(.{}),
    thread_used: [max_threads]bool = @splat(false),
    timers: [max_timers]TimerSlot = @splat(.{}),
    timer_used: [max_timers]bool = @splat(false),
    cpu_hz: u32 = 0,
    last_ticks: u32 = 0,
    tick_epoch: u64 = 0,
    ready: bool = false,
};

const is_thumb = (@import("builtin").cpu.arch == .thumb);

fn irqSave() u32 {
    if (comptime is_thumb) {
        const primask = asm volatile ("mrs %[out], primask"
            : [out] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return primask;
    }
    return 0;
}

fn irqRestore(primask: u32) void {
    if (comptime is_thumb) {
        if ((primask & 1) == 0) {
            asm volatile ("cpsie i" ::: .{ .memory = true });
        }
    }
}

var rtos_state: RtosState = .{};
var thread_stacks: [max_threads][thread_stack_bytes]u8 = @splat(@splat(0));

pub export fn priv_ra8_esp_hosted_rtos_slot_take(used_opt: ?[*]bool, count: u32) callconv(.c) u32 {
    const used = used_opt orelse return count;
    const saved = irqSave();
    defer irqRestore(saved);
    for (0..count) |i| {
        if (!used[i]) {
            used[i] = true;
            return @intCast(i);
        }
    }
    return count;
}

pub export fn priv_ra8_esp_hosted_rtos_slot_index(
    handle_opt: ?*const anyopaque,
    base_opt: ?*const anyopaque,
    stride: usize,
    count: u32,
    used_opt: ?[*]const bool,
) callconv(.c) u32 {
    const handle = handle_opt orelse return count;
    const base = base_opt orelse return count;
    const used = used_opt orelse return count;
    if (stride == 0) return count;
    const target_addr = @intFromPtr(handle);
    const base_addr = @intFromPtr(base);
    for (0..count) |i| {
        const byte_off = std.math.mul(usize, i, stride) catch return count;
        const slot_addr = std.math.add(usize, base_addr, byte_off) catch return count;
        if (slot_addr == target_addr and used[i]) return @intCast(i);
    }
    return count;
}

fn copyName(dst: *[name_max - 1:0]tx.CHAR, src_opt: ?[*:0]const u8) void {
    dst.* = @splat(0);
    const src = src_opt orelse return;
    var n: usize = 0;
    while (n < name_max - 1 and src[n] != 0) : (n += 1) {
        dst[n] = src[n];
    }
}

fn threadEntry(index: tx.ULONG) callconv(.c) void {
    if (index >= max_threads) return;
    const idx: usize = @intCast(index);
    if (rtos_state.thread_used[idx]) {
        if (rtos_state.threads[idx].entry) |cb| cb(rtos_state.threads[idx].arg);
    }
}

fn timerExpiry(index: tx.ULONG) callconv(.c) void {
    if (index >= max_timers) return;
    const idx: usize = @intCast(index);
    if (rtos_state.timer_used[idx]) {
        if (rtos_state.timers[idx].cb_fn) |cb| cb(rtos_state.timers[idx].arg);
    }
}

fn spinUs(usec: u32) void {
    const iters = priv_ra8_esp_hosted_rtos_us_spin_iters(rtos_state.cpu_hz, usec);
    var sink: u32 = 0;
    for (0..spin_iters_max) |i| {
        if (i >= iters) break;
        @as(*volatile u32, &sink).* = @as(*volatile u32, &sink).* + 1;
    }
}

pub export fn priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout_ms: i32) callconv(.c) u32 {
    if (timeout_ms < 0) return @intCast(tx.TX_WAIT_FOREVER);
    if (timeout_ms == 0) return @intCast(tx.TX_NO_WAIT);
    return @as(u32, @intCast(timeout_ms)) / ms_per_tick;
}

pub export fn priv_ra8_esp_hosted_rtos_us_spin_iters(cpu_hz: u32, usec: u32) callconv(.c) u32 {
    if (cpu_hz == 0 or usec == 0) return 0;
    const cycles_per_us: u64 = cpu_hz / hz_per_mhz;
    const iters: u64 = (cycles_per_us * @as(u64, usec)) / spin_cycles_per_iter;
    if (iters == 0) return 1;
    return @intCast(@min(iters, @as(u64, spin_iters_max)));
}

fn hThreadCreate(
    tname: ?[*:0]const u8,
    tprio: u32,
    tstack_size: u32,
    start_opt: ?ThreadEntryFn,
    sr_arg: ?*anyopaque,
) callconv(.c) ?*anyopaque {
    if (!rtos_state.ready) return null;
    const start_routine = start_opt orelse return null;
    if (tstack_size < tx.TX_MINIMUM_STACK or tstack_size > thread_stack_bytes) return null;

    const idx = priv_ra8_esp_hosted_rtos_slot_take(&rtos_state.thread_used, @intCast(max_threads));
    if (idx == @as(u32, @intCast(max_threads))) {
        abi.ra8_log_emit_error(rtos_tag, "thread table exhausted");
        return null;
    }
    const slot = &rtos_state.threads[idx];
    slot.entry = start_routine;
    slot.arg = sr_arg;
    copyName(&slot.name, tname);
    if (tx.threadCreate(
        &slot.cb,
        &slot.name,
        threadEntry,
        @as(tx.ULONG, idx),
        &thread_stacks[idx],
        @as(tx.ULONG, tstack_size),
        @as(tx.UINT, @intCast(tprio)),
        @as(tx.UINT, @intCast(tprio)),
        tx.TX_NO_TIME_SLICE,
        tx.TX_AUTO_START,
    ) != tx.TX_SUCCESS) {
        const saved = irqSave();
        slot.entry = null;
        slot.arg = null;
        rtos_state.thread_used[idx] = false;
        irqRestore(saved);
        return null;
    }
    return slot;
}

fn hThreadCancel(thread_handle: ?*anyopaque) callconv(.c) i32 {
    const idx = priv_ra8_esp_hosted_rtos_slot_index(
        thread_handle,
        &rtos_state.threads,
        @sizeOf(ThreadSlot),
        @intCast(max_threads),
        &rtos_state.thread_used,
    );
    if (idx == @as(u32, @intCast(max_threads))) return abi.RET_INVALID;
    var rc: i32 = abi.RET_OK;
    if (tx.threadTerminate(&rtos_state.threads[idx].cb) != tx.TX_SUCCESS) rc = abi.RET_FAIL;
    if (tx.threadDelete(&rtos_state.threads[idx].cb) != tx.TX_SUCCESS) rc = abi.RET_FAIL;
    const saved = irqSave();
    rtos_state.threads[idx].entry = null;
    rtos_state.threads[idx].arg = null;
    rtos_state.thread_used[idx] = false;
    irqRestore(saved);
    return rc;
}

fn hThreadYield() callconv(.c) void {
    if (rtos_state.ready) tx.threadRelinquish();
}

fn hMsleep(mseconds: u32) callconv(.c) u32 {
    if (rtos_state.ready) {
        _ = tx.threadSleep(@as(tx.ULONG, @intCast(mseconds)) *| @as(tx.ULONG, ms_per_tick));
    }
    return mseconds;
}

fn hSleep(seconds: u32) callconv(.c) u32 {
    _ = hMsleep(seconds *| @as(u32, ms_per_sec));
    return seconds;
}

fn hUsleep(useconds: u32) callconv(.c) u32 {
    if (useconds == 0) return 0;
    const whole_ms: u32 = @as(u32, @intCast(useconds)) / us_per_ms;
    const rem_us: u32 = @as(u32, @intCast(useconds)) % us_per_ms;
    if (whole_ms > 0) _ = hMsleep(whole_ms);
    spinUs(rem_us);
    return useconds;
}

fn hBlockingDelay(number: u32) callconv(.c) u32 {
    const iters: u32 = @min(@as(u32, @intCast(number)), delay_iters_max);
    var sink: u32 = 0;
    for (0..delay_iters_max) |i| {
        if (i >= iters) break;
        @as(*volatile u32, &sink).* = @as(*volatile u32, &sink).* + 1;
    }
    return number;
}

fn hTimerStart(
    name: ?[*:0]const u8,
    duration_ms: i32,
    timer_type: i32,
    timeout_opt: ?TimerCbFn,
    arg: ?*anyopaque,
) callconv(.c) ?*anyopaque {
    if (!rtos_state.ready or duration_ms <= 0) return null;
    const timeout_handler = timeout_opt orelse return null;
    if (timer_type != abi.H_TIMER_TYPE_ONESHOT and timer_type != abi.H_TIMER_TYPE_PERIODIC) {
        return null;
    }
    const idx = priv_ra8_esp_hosted_rtos_slot_take(&rtos_state.timer_used, @intCast(max_timers));
    if (idx == @as(u32, @intCast(max_timers))) {
        abi.ra8_log_emit_error(rtos_tag, "timer table exhausted");
        return null;
    }
    const slot = &rtos_state.timers[idx];
    slot.cb_fn = timeout_handler;
    slot.arg = arg;
    copyName(&slot.name, name);
    const ticks: tx.ULONG = @intCast(priv_ra8_esp_hosted_rtos_ms_to_ticks(duration_ms));
    const repeat: tx.ULONG = if (timer_type == abi.H_TIMER_TYPE_PERIODIC) ticks else 0;
    if (tx.timerCreate(
        &slot.cb,
        &slot.name,
        timerExpiry,
        @as(tx.ULONG, idx),
        ticks,
        repeat,
        tx.TX_AUTO_ACTIVATE,
    ) != tx.TX_SUCCESS) {
        const saved = irqSave();
        slot.cb_fn = null;
        slot.arg = null;
        rtos_state.timer_used[idx] = false;
        irqRestore(saved);
        return null;
    }
    return slot;
}

fn hTimerStop(timer_handle: ?*anyopaque) callconv(.c) i32 {
    const idx = priv_ra8_esp_hosted_rtos_slot_index(
        timer_handle,
        &rtos_state.timers,
        @sizeOf(TimerSlot),
        @intCast(max_timers),
        &rtos_state.timer_used,
    );
    if (idx == @as(u32, @intCast(max_timers))) return abi.RET_INVALID;
    var rc: i32 = abi.RET_OK;
    if (tx.timerDeactivate(&rtos_state.timers[idx].cb) != tx.TX_SUCCESS) rc = abi.RET_FAIL;
    if (tx.timerDelete(&rtos_state.timers[idx].cb) != tx.TX_SUCCESS) rc = abi.RET_FAIL;
    const saved = irqSave();
    rtos_state.timers[idx].cb_fn = null;
    rtos_state.timers[idx].arg = null;
    rtos_state.timer_used[idx] = false;
    irqRestore(saved);
    return rc;
}

fn hGetTimeMs() callconv(.c) u64 {
    const saved = irqSave();
    defer irqRestore(saved);
    if (!rtos_state.ready) return 0;
    const now: u32 = @truncate(tx.timeGet());
    if (now < rtos_state.last_ticks) {
        rtos_state.tick_epoch +%= @as(u64, std.math.maxInt(u32)) + 1;
    }
    rtos_state.last_ticks = now;
    return (rtos_state.tick_epoch +% @as(u64, now)) *% @as(u64, ms_per_tick);
}

pub export fn priv_ra8_esp_hosted_rtos_is_ready() callconv(.c) bool {
    return rtos_state.ready;
}

pub export fn priv_ra8_esp_hosted_rtos_init() callconv(.c) abi.ra8_err_t {
    if (rtos_state.ready) {
        abi.ra8_log_emit_error(rtos_tag, "RTOS substrate already initialised");
        return abi.k_ra8_err_invalid_state;
    }
    rtos_state = .{};
    const pool_err = abi.priv_ra8_esp_hosted_rtos_pool_init();
    if (pool_err != abi.k_ra8_ok) {
        abi.ra8_log_emit_error_val(rtos_tag, "byte pools refused", pool_err);
        return pool_err;
    }
    const sync_err = abi.priv_ra8_esp_hosted_rtos_sync_init();
    if (sync_err != abi.k_ra8_ok) {
        abi.ra8_log_emit_error_val(rtos_tag, "sync tables refused", sync_err);
        return sync_err;
    }
    var cpu_hz: u32 = 0;
    const core = abi.FwClockModule{ .kind = abi.k_fw_clock_module_core, .index = 0 };
    if (abi.fw_clock_rate_for(abi.ra8_board_clock(), core, &cpu_hz) != abi.k_ra8_ok) {
        cpu_hz = default_cpu_hz;
        abi.ra8_log_emit_warn(rtos_tag, "core rate query failed; usleep uses the fallback rate");
    }
    rtos_state.cpu_hz = cpu_hz;
    rtos_state.last_ticks = @truncate(tx.timeGet());
    rtos_state.ready = true;
    return abi.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_rtos_deinit() callconv(.c) abi.ra8_err_t {
    if (!rtos_state.ready) {
        abi.ra8_log_emit_error(rtos_tag, "RTOS substrate not initialised");
        return abi.k_ra8_err_not_initialized;
    }
    var worst: abi.ra8_err_t = abi.k_ra8_ok;
    for (0..max_timers) |i| {
        if (rtos_state.timer_used[i] and hTimerStop(&rtos_state.timers[i]) != abi.RET_OK) {
            worst = abi.k_ra8_err_rtos_error;
        }
    }
    for (0..max_threads) |i| {
        if (rtos_state.thread_used[i] and hThreadCancel(&rtos_state.threads[i]) != abi.RET_OK) {
            worst = abi.k_ra8_err_rtos_error;
        }
    }
    if (abi.priv_ra8_esp_hosted_rtos_sync_deinit() != abi.k_ra8_ok) worst = abi.k_ra8_err_rtos_error;
    if (abi.priv_ra8_esp_hosted_rtos_pool_deinit() != abi.k_ra8_ok) worst = abi.k_ra8_err_rtos_error;
    if (worst == abi.k_ra8_ok) {
        rtos_state = .{};
    } else {
        rtos_state.ready = false;
    }
    return worst;
}

pub export fn priv_ra8_esp_hosted_rtos_bind(out_opt: ?*abi.HostedOsiFuncs) callconv(.c) abi.ra8_err_t {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(rtos_tag, "vtable is NULL");
        return abi.k_ra8_err_null_ptr;
    };
    out._h_thread_create = hThreadCreate;
    out._h_thread_cancel = hThreadCancel;
    out._h_thread_yield = hThreadYield;
    out._h_msleep = hMsleep;
    out._h_usleep = hUsleep;
    out._h_sleep = hSleep;
    out._h_blocking_delay = hBlockingDelay;
    out._h_timer_start = hTimerStart;
    out._h_timer_stop = hTimerStop;
    out._h_get_time_ms = hGetTimeMs;
    return abi.k_ra8_ok;
}
