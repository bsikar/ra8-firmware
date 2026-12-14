//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `ra8_wdt_supervisor`: the nine symbols declared by the
//! unchanged `inc/ra8_wdt_supervisor.h`, the singleton module state, and the
//! ThreadX seam.
//!
//! The kernel seam is the only part that varies by target. The deleted C kept a
//! private header full of `static inline` ThreadX stand-ins for the host unit
//! build (`RA8_OFF_TARGET`) and pulled the real `tx_api.h` on silicon; this file
//! carries both halves behind the `off-target` build option, which defaults from
//! the target so CMake passes nothing.

const std = @import("std");
const core = @import("internal/root.zig");
const build_config = @import("build_config");

/// True on the host unit build, where ThreadX is not linked.
const off_target = build_config.off_target;

/// `ra8_err_t` values this module returns. The enum is 16-bit in `ra8_err.h`.
const Err = struct {
    const ok: u16 = 0x000;
    const no_mem: u16 = 0x102;
    const invalid_arg: u16 = 0x103;
    const not_found: u16 = 0x106;
    const busy: u16 = 0x109;
    const not_initialized: u16 = 0x10F;
    const rtos_thread_create: u16 = 0x302;
    const rtos_mutex: u16 = 0x304;
    const null_ptr: u16 = 0x504;
};

/// Mirror of `ra8_wdt_sup_cfg_t`.
pub const Cfg = extern struct {
    stack: ?*anyopaque,
    stack_size_bytes: u32,
    priority: u32,
    refresh_period_ms: u32,
};

/// Mirror of `ra8_wdt_sup_now_fn_t`.
pub const NowFn = *const fn () callconv(.c) u32;
/// Mirror of `ra8_wdt_sup_refresh_fn_t`.
pub const RefreshFn = *const fn () callconv(.c) void;

comptime {
    const word = @sizeOf(usize);
    std.debug.assert(@offsetOf(Cfg, "stack") == 0);
    std.debug.assert(@offsetOf(Cfg, "stack_size_bytes") == word);
    std.debug.assert(@offsetOf(Cfg, "priority") == word + 4);
    std.debug.assert(@offsetOf(Cfg, "refresh_period_ms") == word + 8);
    std.debug.assert(@alignOf(Cfg) == word);
}

/// The WDT kick the default refresh hook wraps. The host unit image supplies
/// it, so host builds keep a strong reference. On silicon it is weak
/// (RA8FW-891): an image that links the HAL resolves it as before, and an
/// image without the HAL (the e-reader NS world, which installs its own hook)
/// links without it. With neither the HAL nor a hook the kick is skipped and
/// the WDT fires, which fails safe.
const ra8_wdt_refresh_deferred = @import("ra8_hal").abi.ra8_wdt_refresh_deferred;
const weak_refresh = @extern(?*const fn () callconv(.c) void, .{
    .name = "ra8_wdt_refresh_deferred",
    .linkage = .weak,
});

/// ThreadX seam.
///
/// On silicon the vendored `tx_api.h` maps every public `tx_*` name onto an
/// error-checking `_txe_*` entry point that takes the control-block size as a
/// trailing argument and rejects a mismatch, so the sizes below have to be
/// exact rather than a generous reserve. They were measured against the
/// vendored ThreadX cortex_m85 GNU port with arm-none-eabi-gcc 13.3:
/// `sizeof(TX_MUTEX) == 52`, `sizeof(TX_THREAD) == 176`. A ThreadX config
/// change that resizes either control block means re-measuring them here.
const tx = struct {
    const success: c_uint = 0;
    const no_inherit: c_uint = 0;
    const no_wait: c_ulong = 0;
    const wait_forever: c_ulong = 0xFFFFFFFF;
    const auto_start: c_uint = 1;
    const no_time_slice: c_ulong = 0;

    const mutex_block_bytes: usize = 52;
    const thread_block_bytes: usize = 176;

    /// Canaries the deleted host shim stamped into its stand-in blocks, kept so
    /// a stray pointer pun between the two is still detectable.
    const mutex_canary: u32 = 0xA5A5A5A5;
    const thread_canary: u32 = 0x5A5A5A5A;

    const object_name: [*:0]const u8 = "ra8_wdt_sup";

    /// Host-only one-shot failure seam.
    ///
    /// The off-target stubs below always succeed, which is what left every
    /// RTOS failure branch in this file unreachable on the host build. A
    /// test names the call it wants to fail; the next matching stub reports
    /// a non-success status exactly once and disarms itself, so a forced
    /// failure never leaks into the following case.
    pub const Call = enum(u32) {
        none = 0,
        mutex_create = 1,
        mutex_get = 2,
        thread_create = 3,
    };

    /// Stand-in for a `TX_*` error: the callers only test against `success`.
    const forced_error: c_uint = 0xFF;

    var forced_call: Call = .none;

    pub fn arm(call: Call) void {
        forced_call = call;
    }

    fn forcedStatus(call: Call) c_uint {
        if (forced_call != call) return success;
        forced_call = .none;
        return forced_error;
    }

    pub const MutexBlock = if (off_target)
        extern struct { magic: u32 = 0 }
    else
        extern struct { words: [16]u64 = @splat(0) };

    pub const ThreadBlock = if (off_target)
        extern struct { magic: u32 = 0 }
    else
        extern struct { words: [32]u64 = @splat(0) };

    const FwOsThreadCfg = extern struct {
        name: ?[*:0]const u8 = null,
        entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
        arg: ?*anyopaque = null,
        stack: ?*anyopaque = null,
        stack_bytes: usize = 0,
        priority: u32 = 2,
    };

    extern fn fw_os_mutex_init(mutex: *anyopaque, recursive: bool) callconv(.c) u16;
    extern fn fw_os_mutex_deinit(mutex: *anyopaque) callconv(.c) u16;
    extern fn fw_os_mutex_lock(mutex: *anyopaque, timeout_ms: u32) callconv(.c) u16;
    extern fn fw_os_mutex_unlock(mutex: *anyopaque) callconv(.c) u16;
    extern fn fw_os_thread_create(thread: *anyopaque, cfg: *const FwOsThreadCfg) callconv(.c) u16;
    extern fn fw_os_thread_delete(thread: *anyopaque) callconv(.c) u16;
    extern fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void;
    extern fn fw_os_uptime_ms() callconv(.c) u32;

    fn fwOsPriority(priority: u32) u32 {
        if (priority <= 3) return priority;
        if (priority <= 8) return 3;
        if (priority <= 16) return 2;
        return 1;
    }

    pub fn mutexWaitOption(has_current_thread: bool) c_ulong {
        return if (has_current_thread) wait_forever else no_wait;
    }

    pub fn mutexCreate(mutex: *MutexBlock) c_uint {
        if (off_target) {
            const rc = forcedStatus(.mutex_create);
            if (rc != success) return rc;
            mutex.magic = mutex_canary;
            return success;
        }
        return @as(c_uint, fw_os_mutex_init(@ptrCast(mutex), false));
    }

    pub fn mutexGet(mutex: *MutexBlock) c_uint {
        if (off_target) return forcedStatus(.mutex_get);
        return @as(c_uint, fw_os_mutex_lock(@ptrCast(mutex), @intCast(wait_forever)));
    }

    pub fn mutexPut(mutex: *MutexBlock) c_uint {
        if (off_target) return success;
        return @as(c_uint, fw_os_mutex_unlock(@ptrCast(mutex)));
    }

    pub fn mutexDelete(mutex: *MutexBlock) c_uint {
        if (off_target) return success;
        return @as(c_uint, fw_os_mutex_deinit(@ptrCast(mutex)));
    }

    fn fwThreadTrampoline(arg: ?*anyopaque) callconv(.c) void {
        if (arg) |fn_ptr| {
            const entry: *const fn (c_ulong) callconv(.c) void = @ptrCast(@alignCast(fn_ptr));
            entry(0);
        }
    }

    pub fn threadCreate(
        thread: *ThreadBlock,
        entry: *const fn (c_ulong) callconv(.c) void,
        stack: ?*anyopaque,
        stack_size_bytes: u32,
        priority: u32,
    ) c_uint {
        if (off_target) {
            const rc = forcedStatus(.thread_create);
            if (rc != success) return rc;
            thread.magic = thread_canary;
            return success;
        }
        const tcfg: FwOsThreadCfg = .{
            .name = object_name,
            .entry = &fwThreadTrampoline,
            .arg = @ptrCast(@constCast(entry)),
            .stack = stack,
            .stack_bytes = @intCast(stack_size_bytes),
            .priority = fwOsPriority(priority),
        };
        return @as(c_uint, fw_os_thread_create(@ptrCast(thread), &tcfg));
    }

    pub fn threadTerminate(thread: *ThreadBlock) c_uint {
        _ = thread;
        return success;
    }

    pub fn threadDelete(thread: *ThreadBlock) c_uint {
        if (off_target) return success;
        return @as(c_uint, fw_os_thread_delete(@ptrCast(thread)));
    }

    pub fn threadSleep(ms: u32) c_uint {
        if (off_target) return success;
        fw_os_thread_sleep_ms(ms);
        return success;
    }

    pub fn timeGet() u32 {
        if (off_target) return 0;
        return fw_os_uptime_ms();
    }
};

/// Singleton module state, the Zig counterpart of the C's `static s_state`.
const State = struct {
    initialized: bool = false,
    started: bool = false,
    cfg: Cfg = .{ .stack = null, .stack_size_bytes = 0, .priority = 0, .refresh_period_ms = 0 },
    registry: core.Registry = .{},
    mutex: tx.MutexBlock = .{},
    thread: tx.ThreadBlock = .{},
    now: ?NowFn = null,
    refresh: ?RefreshFn = null,
};

var state: State = .{};

/// Host-only test seam: arm a one-shot ThreadX failure inside this archive.
///
/// The deleted C exposed the same entry point under `RA8_OFF_TARGET` because
/// its shim stubs were `static inline` and each translation unit owned a
/// private slot. The Zig archive has one slot, but the C suites still need a
/// way to reach it, so the symbol keeps its name and its host-only linkage.
fn forceRtosFailure(call: u32) callconv(.c) void {
    tx.arm(std.enums.fromInt(tx.Call, call) orelse .none);
}

comptime {
    if (off_target) {
        @export(&forceRtosFailure, .{ .name = "ra8_wdt_supervisor_test_force_rtos_failure" });
    }
}

/// Default monotonic-time hook: `tx_time_get` scaled by the kernel tick.
fn defaultNow() callconv(.c) u32 {
    return if (off_target) tx.timeGet() *% core.default_tick_ms else tx.timeGet();
}

/// Default WDT-refresh hook.
fn defaultRefresh() callconv(.c) void {
    if (off_target) return ra8_wdt_refresh_deferred();
    if (weak_refresh) |kick| kick();
}

/// Read the monotonic clock through the installed hook.
///
/// The C dereferenced `s_state.now` unconditionally on every post-init path,
/// where init has always installed a hook. Falling back to the default instead
/// of trapping is a hardening on a path that is unreachable through the public
/// API.
fn nowMs() u32 {
    const hook = state.now orelse defaultNow;
    return hook();
}

/// The supervisor thread body: tick, then sleep one refresh period.
fn threadEntry(arg: c_ulong) callconv(.c) void {
    _ = arg;
    while (true) {
        var refreshed: bool = false;
        _ = ra8_wdt_supervisor_tick(&refreshed);
        _ = tx.threadSleep(state.cfg.refresh_period_ms);
    }
}

pub export fn ra8_wdt_supervisor_init(cfg: ?*const Cfg) callconv(.c) u16 {
    const view: ?core.CfgView = if (cfg) |block| .{
        .has_stack = block.stack != null,
        .stack_size_bytes = block.stack_size_bytes,
        .priority = block.priority,
        .refresh_period_ms = block.refresh_period_ms,
    } else null;
    if (core.validateCfg(view)) |fault| {
        return switch (fault) {
            .null_ptr => Err.null_ptr,
            .invalid_arg => Err.invalid_arg,
        };
    }
    if (state.initialized) return Err.busy;

    state.registry.clear();
    state.cfg = cfg.?.*;
    state.now = defaultNow;
    state.refresh = defaultRefresh;
    state.started = false;

    if (tx.mutexCreate(&state.mutex) != tx.success) return Err.rtos_mutex;

    state.initialized = true;
    return Err.ok;
}

pub export fn ra8_wdt_supervisor_deinit() callconv(.c) u16 {
    if (state.initialized) {
        if (state.started) {
            _ = tx.threadTerminate(&state.thread);
            _ = tx.threadDelete(&state.thread);
        }
        _ = tx.mutexDelete(&state.mutex);
    }
    state = .{};
    return Err.ok;
}

pub export fn ra8_wdt_supervisor_register_thread(
    name: ?[*:0]const u8,
    deadline_ms: u32,
    out_handle: ?*u8,
) callconv(.c) u16 {
    const handle_out = out_handle orelse return Err.null_ptr;
    handle_out.* = core.handle_invalid;

    const name_ptr = name orelse return Err.null_ptr;
    if (deadline_ms == 0) return Err.invalid_arg;
    if (!state.initialized) return Err.not_initialized;

    if (tx.mutexGet(&state.mutex) != tx.success) return Err.rtos_mutex;

    var result: u16 = Err.no_mem;
    if (state.registry.findFree()) |idx| {
        state.registry.fill(idx, name_ptr, deadline_ms, nowMs());
        handle_out.* = idx;
        result = Err.ok;
    }

    _ = tx.mutexPut(&state.mutex);
    return result;
}

pub export fn ra8_wdt_supervisor_checkin(handle: u8) callconv(.c) u16 {
    if (handle >= core.max_threads) return Err.invalid_arg;
    if (!state.initialized) return Err.not_initialized;

    if (tx.mutexGet(&state.mutex) != tx.success) return Err.rtos_mutex;

    var result: u16 = Err.not_found;
    if (state.registry.isRegistered(handle)) {
        state.registry.slots[handle].last_checkin_ms = nowMs();
        result = Err.ok;
    }

    _ = tx.mutexPut(&state.mutex);
    return result;
}

pub export fn ra8_wdt_supervisor_start() callconv(.c) u16 {
    if (!state.initialized) return Err.not_initialized;
    if (state.started) return Err.busy;

    const rc = tx.threadCreate(
        &state.thread,
        threadEntry,
        state.cfg.stack,
        state.cfg.stack_size_bytes,
        state.cfg.priority,
    );
    if (rc != tx.success) return Err.rtos_thread_create;

    state.started = true;
    return Err.ok;
}

pub export fn ra8_wdt_supervisor_tick(out_did_refresh: ?*bool) callconv(.c) u16 {
    if (!state.initialized) {
        if (out_did_refresh) |out| out.* = false;
        return Err.not_initialized;
    }

    if (tx.mutexGet(&state.mutex) != tx.success) {
        if (out_did_refresh) |out| out.* = false;
        return Err.rtos_mutex;
    }

    const verdict = state.registry.verdict(nowMs());

    _ = tx.mutexPut(&state.mutex);

    const will_refresh = verdict.willRefresh();
    if (will_refresh) {
        if (state.refresh) |hook| hook();
    }
    if (out_did_refresh) |out| out.* = will_refresh;
    return Err.ok;
}

pub export fn ra8_wdt_supervisor_set_now_hook(now: ?NowFn) callconv(.c) u16 {
    state.now = now orelse defaultNow;
    return Err.ok;
}

pub export fn ra8_wdt_supervisor_set_refresh_hook(refresh: ?RefreshFn) callconv(.c) u16 {
    state.refresh = refresh orelse defaultRefresh;
    return Err.ok;
}

pub fn mutexWaitOptionForThread(has_current_thread: bool) c_ulong {
    return tx.mutexWaitOption(has_current_thread);
}

pub export fn ra8_wdt_supervisor_thread_count() callconv(.c) u8 {
    return state.registry.used();
}
