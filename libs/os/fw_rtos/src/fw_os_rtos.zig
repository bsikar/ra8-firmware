//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_os` binding backed by `fw_rtos`
//! (`RA8FW-1621`).
//!
//! Provides both:
//! - Pure, host-testable mapping helpers (`ticksForMs`, `msForTicks`,
//! `priorityForBand`, `errForRtos`).
//! - `FwOsRuntime(cfg)`: caller-owned `fw_os_*_t` control-block placement and
//! forwarding onto a `Kernel(cfg)`.

const std = @import("std");
const cfg_mod = @import("config.zig");
const sched_mod = @import("scheduler.zig");
const sync_mod = @import("sync.zig");

pub const k_ra8_ok: u16 = 0;
pub const k_ra8_err_no_mem: u16 = 0x102;
pub const k_ra8_err_invalid_arg: u16 = 0x103;
pub const k_ra8_err_invalid_state: u16 = 0x104;
pub const k_ra8_err_invalid_size: u16 = 0x105;
pub const k_ra8_err_not_supported: u16 = 0x107;
pub const k_ra8_err_timeout: u16 = 0x108;
pub const k_ra8_err_busy: u16 = 0x109;
pub const k_ra8_err_would_block: u16 = 0x10B;
pub const k_ra8_err_not_initialized: u16 = 0x10F;
pub const k_ra8_err_access_denied: u16 = 0x112;
pub const k_ra8_err_rtos_error: u16 = 0x301;

pub const k_fw_os_no_wait: u32 = cfg_mod.no_wait;
pub const k_fw_os_wait_forever: u32 = cfg_mod.wait_forever;

pub const k_fw_os_thread_storage_words: usize = 32;
pub const k_fw_os_mutex_storage_words: usize = 16;
pub const k_fw_os_sem_storage_words: usize = 16;
pub const k_fw_os_queue_storage_words: usize = 16;

pub const ThreadStorage = extern struct {
    storage: [k_fw_os_thread_storage_words]u64 = @splat(0),
};
pub const MutexStorage = extern struct {
    storage: [k_fw_os_mutex_storage_words]u64 = @splat(0),
};
pub const SemStorage = extern struct {
    storage: [k_fw_os_sem_storage_words]u64 = @splat(0),
};

pub const ThreadCfgC = extern struct {
    name: ?[*:0]const u8 = null,
    entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    stack: ?*anyopaque = null,
    stack_bytes: usize = 0,
    priority: u32 = 2,
};

/// Convert an `fw_os` millisecond bound into `fw_rtos` ticks (ceiling,
/// clamped below `wait_forever`).
pub fn ticksForMs(timeout_ms: u32, tick_hz: u32) u32 {
    return cfg_mod.msToTicks(timeout_ms, tick_hz);
}

/// Convert a kernel tick count into wrapping 32-bit milliseconds.
pub fn msForTicks(ticks: u64, tick_hz: u32) u32 {
    if (tick_hz == 0) return 0;
    const ms: u128 = (@as(u128, ticks) * 1000) / @as(u128, tick_hz);
    return @truncate(ms);
}

/// Map a 4-band portable `fw_os_priority_t` (0=idle .. 3=high) onto
/// `fw_rtos` priority scale (0..31, lower is more urgent).
pub fn priorityForBand(band: u32) cfg_mod.Priority {
    return switch (band) {
        0 => cfg_mod.prio_idle,
        1 => cfg_mod.prio_low,
        3 => cfg_mod.prio_high,
        else => cfg_mod.prio_normal,
    };
}

/// Map an `RtosError` onto an `ra8_err_t` satisfying `fw_os.h`.
pub fn errForRtos(err: cfg_mod.RtosError, waited: bool) u16 {
    return switch (err) {
        error.InvalidArg, error.InvalidStack, error.OutOfRange => k_ra8_err_invalid_arg,
        error.OutOfSlots => k_ra8_err_no_mem,
        error.AlreadyStarted, error.NotStarted, error.InvalidState, error.Deadlock => k_ra8_err_invalid_state,
        error.WouldBlock, error.QueueFull, error.QueueEmpty => if (waited) k_ra8_err_timeout else k_ra8_err_would_block,
        error.TimedOut, error.WaitAborted => k_ra8_err_timeout,
        error.NotOwner, error.PermissionDenied => k_ra8_err_access_denied,
        error.NotSupported => k_ra8_err_not_supported,
    };
}

const k_thread_magic: u32 = 0x5A52_5448; // "ZRTH"
const k_mutex_magic: u32 = 0x5A52_4D58; // "ZRMX"
const k_sem_magic: u32 = 0x5A52_5345; // "ZRSE"
const k_min_stack_bytes: usize = 128;

pub fn FwOsRuntime(comptime cfg: cfg_mod.KernelConfig) type {
    const KernelType = sched_mod.Kernel(cfg);
    const MutexType = sync_mod.Mutex(cfg);
    const SemType = sync_mod.Semaphore(cfg);

    const InternalThread = struct {
        tid: cfg_mod.ThreadId = cfg_mod.invalid_tid,
        entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
        arg: ?*anyopaque = null,
        magic: u32 = 0,
    };

    const InternalMutex = struct {
        mtx: MutexType = undefined,
        magic: u32 = 0,
    };

    const InternalSem = struct {
        sem: SemType = undefined,
        magic: u32 = 0,
    };

    comptime {
        std.debug.assert(@sizeOf(InternalThread) <= @sizeOf(ThreadStorage));
        std.debug.assert(@sizeOf(InternalMutex) <= @sizeOf(MutexStorage));
        std.debug.assert(@sizeOf(InternalSem) <= @sizeOf(SemStorage));
        std.debug.assert(@alignOf(InternalThread) <= @alignOf(ThreadStorage));
        std.debug.assert(@alignOf(InternalMutex) <= @alignOf(MutexStorage));
        std.debug.assert(@alignOf(InternalSem) <= @alignOf(SemStorage));
    }

    return struct {
        pub var bound_kernel: ?*KernelType = null;

        pub fn bind(kernel: *KernelType) void {
            bound_kernel = kernel;
        }

        fn threadTrampoline(arg_word: usize) void {
            if (arg_word == 0) return;
            const self: *InternalThread = @ptrFromInt(arg_word);
            if (self.magic == k_thread_magic) {
                if (self.entry) |fn_ptr| {
                    fn_ptr(self.arg);
                }
            }
        }

        pub fn threadCreate(thread_opt: ?*ThreadStorage, tcfg_opt: ?*const ThreadCfgC) u16 {
            const k = bound_kernel orelse return k_ra8_err_not_initialized;
            const thread_ptr = thread_opt orelse return k_ra8_err_invalid_arg;
            const tcfg = tcfg_opt orelse return k_ra8_err_invalid_arg;
            if (tcfg.entry == null or tcfg.stack == null or tcfg.stack_bytes < k_min_stack_bytes) {
                return k_ra8_err_invalid_arg;
            }
            if (tcfg.priority > 3) return k_ra8_err_invalid_arg;

            const self: *InternalThread = @ptrCast(@alignCast(thread_ptr));
            self.entry = tcfg.entry;
            self.arg = tcfg.arg;
            self.magic = k_thread_magic;

            const stack_ptr: [*]u8 = @ptrCast(tcfg.stack.?);
            const name_slice: []const u8 = if (tcfg.name) |n| std.mem.span(n) else "fw_os";
            const tid = k.createThread(.{
                .name = name_slice,
                .entry = &threadTrampoline,
                .arg = @intFromPtr(self),
                .priority = priorityForBand(tcfg.priority),
                .stack = stack_ptr[0..tcfg.stack_bytes],
                .auto_start = false,
            }) catch |err| {
                self.magic = 0;
                return errForRtos(err, false);
            };
            self.tid = tid;
            k.resumeThread(tid) catch |err| {
                self.magic = 0;
                self.tid = cfg_mod.invalid_tid;
                return errForRtos(err, false);
            };
            return k_ra8_ok;
        }

        pub fn threadDelete(thread_opt: ?*ThreadStorage) u16 {
            const k = bound_kernel orelse return k_ra8_err_not_initialized;
            const thread_ptr = thread_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalThread = @ptrCast(@alignCast(thread_ptr));
            if (self.magic != k_thread_magic) return k_ra8_err_invalid_state;
            if (k.currentThread()) |cur| {
                if (cur == self.tid) return k_ra8_err_invalid_state;
            }
            k.terminateThread(self.tid) catch |err| return errForRtos(err, false);
            self.magic = 0;
            self.tid = cfg_mod.invalid_tid;
            return k_ra8_ok;
        }

        pub fn threadSleepMs(ms: u32) void {
            const k = bound_kernel orelse return;
            if (ms == 0) {
                k.yield() catch {};
                return;
            }
            const ticks = ticksForMs(ms, cfg.tick_hz);
            k.sleep(ticks) catch {};
        }

        pub fn threadYield() void {
            const k = bound_kernel orelse return;
            k.yield() catch {};
        }

        pub fn mutexInit(mutex_opt: ?*MutexStorage, recursive: bool) u16 {
            const k = bound_kernel orelse return k_ra8_err_not_initialized;
            const mutex_ptr = mutex_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
            self.mtx = MutexType.init(k, recursive) catch |err| return errForRtos(err, false);
            self.magic = k_mutex_magic;
            return k_ra8_ok;
        }

        pub fn mutexDeinit(mutex_opt: ?*MutexStorage) u16 {
            const mutex_ptr = mutex_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
            if (self.magic != k_mutex_magic) return k_ra8_err_invalid_state;
            self.mtx.deinit() catch |err| {
                if (err == error.WouldBlock) return k_ra8_err_busy;
                return errForRtos(err, false);
            };
            self.magic = 0;
            return k_ra8_ok;
        }

        pub fn mutexLock(mutex_opt: ?*MutexStorage, timeout_ms: u32) u16 {
            const k = bound_kernel orelse return k_ra8_err_not_initialized;
            const mutex_ptr = mutex_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
            if (self.magic != k_mutex_magic) return k_ra8_err_invalid_state;
            if (!k.started or k.currentThread() == null) return k_ra8_ok;
            const waited = timeout_ms != 0;
            const ticks = ticksForMs(timeout_ms, cfg.tick_hz);
            self.mtx.lock(ticks) catch |err| return errForRtos(err, waited);
            return k_ra8_ok;
        }

        pub fn mutexUnlock(mutex_opt: ?*MutexStorage) u16 {
            const k = bound_kernel orelse return k_ra8_err_not_initialized;
            const mutex_ptr = mutex_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
            if (self.magic != k_mutex_magic) return k_ra8_err_invalid_state;
            if (!k.started or k.currentThread() == null) return k_ra8_ok;
            self.mtx.unlock() catch |err| return errForRtos(err, false);
            return k_ra8_ok;
        }

        pub fn semInit(sem_opt: ?*SemStorage, initial_count: u32) u16 {
            const k = bound_kernel orelse return k_ra8_err_not_initialized;
            const sem_ptr = sem_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
            self.sem = SemType.init(k, initial_count, std.math.maxInt(u32)) catch |err| return errForRtos(err, false);
            self.magic = k_sem_magic;
            return k_ra8_ok;
        }

        pub fn semDeinit(sem_opt: ?*SemStorage) u16 {
            const sem_ptr = sem_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
            if (self.magic != k_sem_magic) return k_ra8_err_invalid_state;
            self.sem.deinit() catch |err| {
                if (err == error.WouldBlock) return k_ra8_err_busy;
                return errForRtos(err, false);
            };
            self.magic = 0;
            return k_ra8_ok;
        }

        pub fn semTake(sem_opt: ?*SemStorage, timeout_ms: u32) u16 {
            const sem_ptr = sem_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
            if (self.magic != k_sem_magic) return k_ra8_err_invalid_state;
            const waited = timeout_ms != 0;
            const ticks = ticksForMs(timeout_ms, cfg.tick_hz);
            self.sem.acquire(ticks) catch |err| return errForRtos(err, waited);
            return k_ra8_ok;
        }

        pub fn semGive(sem_opt: ?*SemStorage) u16 {
            const sem_ptr = sem_opt orelse return k_ra8_err_invalid_arg;
            const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
            if (self.magic != k_sem_magic) return k_ra8_err_invalid_state;
            self.sem.release() catch |err| return errForRtos(err, false);
            return k_ra8_ok;
        }

        pub fn uptimeMs() u32 {
            const k = bound_kernel orelse return 0;
            return msForTicks(k.ticks, cfg.tick_hz);
        }

        pub fn tickHz() u32 {
            return cfg.tick_hz;
        }

        pub fn irqLock() u32 {
            return cfg_mod.enterCritical();
        }

        pub fn irqUnlock(key: u32) void {
            cfg_mod.exitCritical(key);
        }

        pub fn exportCSymbols() void {
            const S = struct {
                export fn fw_os_thread_create(t: ?*ThreadStorage, c: ?*const ThreadCfgC) callconv(.c) u16 {
                    return threadCreate(t, c);
                }
                export fn fw_os_thread_delete(t: ?*ThreadStorage) callconv(.c) u16 {
                    return threadDelete(t);
                }
                export fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void {
                    threadSleepMs(ms);
                }
                export fn fw_os_thread_yield() callconv(.c) void {
                    threadYield();
                }
                export fn fw_os_mutex_init(m: ?*MutexStorage, r: bool) callconv(.c) u16 {
                    return mutexInit(m, r);
                }
                export fn fw_os_mutex_deinit(m: ?*MutexStorage) callconv(.c) u16 {
                    return mutexDeinit(m);
                }
                export fn fw_os_mutex_lock(m: ?*MutexStorage, ms: u32) callconv(.c) u16 {
                    return mutexLock(m, ms);
                }
                export fn fw_os_mutex_unlock(m: ?*MutexStorage) callconv(.c) u16 {
                    return mutexUnlock(m);
                }
                export fn fw_os_sem_init(s: ?*SemStorage, init_cnt: u32) callconv(.c) u16 {
                    return semInit(s, init_cnt);
                }
                export fn fw_os_sem_deinit(s: ?*SemStorage) callconv(.c) u16 {
                    return semDeinit(s);
                }
                export fn fw_os_sem_take(s: ?*SemStorage, ms: u32) callconv(.c) u16 {
                    return semTake(s, ms);
                }
                export fn fw_os_sem_give(s: ?*SemStorage) callconv(.c) u16 {
                    return semGive(s);
                }
                export fn fw_os_uptime_ms() callconv(.c) u32 {
                    return uptimeMs();
                }
                export fn fw_os_tick_hz() callconv(.c) u32 {
                    return tickHz();
                }
                export fn fw_os_irq_lock() callconv(.c) u32 {
                    return irqLock();
                }
                export fn fw_os_irq_unlock(key: u32) callconv(.c) void {
                    irqUnlock(key);
                }
            };
            _ = S;
        }
    };
}
