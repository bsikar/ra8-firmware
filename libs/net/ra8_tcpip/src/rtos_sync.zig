//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native `fw_rtos` thread, mutex, and sleep primitives for `ra8_tcpip`.
//! - Freestanding ARM (`rtos_backend == 1`): binds directly to `fw_rtos` (`rtos_runtime.kernel` / `rtos.Mutex`).
//! - Linux host (`rtos_backend == 2`): binds directly to POSIX/Zig threads & `pthread_mutex_t`.
//! - Unit tests (`builtin.is_test` or `rtos_backend == 0`): uses injectable `Ops` DI seam.

const std = @import("std");
const builtin = @import("builtin");
const opts = @import("rtos_sync_options");

const use_rtos = opts.rtos_backend == 1;
const use_posix = opts.rtos_backend == 2;

pub const ThreadEntry = *const fn (usize) void;

pub const ThreadConfig = struct {
    name: []const u8,
    entry: ThreadEntry,
    arg: usize = 0,
    stack: []u8,
    priority: u32 = 4,
};

pub const Ops = struct {
    mutex_init: ?*const fn (mutex: *Mutex, name: []const u8, priority_inherit: bool) bool = null,
    mutex_deinit: ?*const fn (mutex: *Mutex) void = null,
    mutex_lock: ?*const fn (mutex: *Mutex) void = null,
    mutex_unlock: ?*const fn (mutex: *Mutex) void = null,
    thread_spawn: ?*const fn (thread: *Thread, cfg: ThreadConfig) bool = null,
    thread_stop: ?*const fn (thread: *Thread) void = null,
    sleep_ticks: ?*const fn (ticks: u32) void = null,
};

var active_ops: Ops = .{};

pub fn setOps(next: Ops) void {
    active_ops = next;
}

pub fn resetOps() void {
    active_ops = .{};
}

const HostBackend = if (use_posix) struct {
    const max_slots: usize = 16;
    var table_lock: std.c.pthread_mutex_t = std.c.PTHREAD_MUTEX_INITIALIZER;
    var mutex_used: [max_slots]bool = @splat(false);
    var mutex_pool: [max_slots]std.c.pthread_mutex_t = @splat(std.c.PTHREAD_MUTEX_INITIALIZER);
    var thread_used: [max_slots]bool = @splat(false);
    var thread_pool: [max_slots]?std.Thread = @splat(null);

    fn allocMutex() ?u8 {
        _ = std.c.pthread_mutex_lock(&table_lock);
        defer _ = std.c.pthread_mutex_unlock(&table_lock);
        for (&mutex_used, 0..) |*u, i| {
            if (!u.*) {
                u.* = true;
                mutex_pool[i] = std.c.PTHREAD_MUTEX_INITIALIZER;
                return @intCast(i);
            }
        }
        return null;
    }

    fn freeMutex(id: u8) void {
        _ = std.c.pthread_mutex_lock(&table_lock);
        defer _ = std.c.pthread_mutex_unlock(&table_lock);
        if (id < max_slots) mutex_used[id] = false;
    }

    fn lockMutex(id: u8) void {
        if (id < max_slots) _ = std.c.pthread_mutex_lock(&mutex_pool[id]);
    }

    fn unlockMutex(id: u8) void {
        if (id < max_slots) _ = std.c.pthread_mutex_unlock(&mutex_pool[id]);
    }

    fn trampoline(entry: ThreadEntry, arg: usize) void {
        entry(arg);
    }

    fn spawnThread(entry: ThreadEntry, arg: usize) ?u8 {
        const idx: u8 = blk: {
            _ = std.c.pthread_mutex_lock(&table_lock);
            defer _ = std.c.pthread_mutex_unlock(&table_lock);
            for (&thread_used, 0..) |*u, i| {
                if (!u.*) {
                    u.* = true;
                    thread_pool[i] = null;
                    break :blk @intCast(i);
                }
            }
            return null;
        };
        const h = std.Thread.spawn(.{}, trampoline, .{ entry, arg }) catch {
            _ = std.c.pthread_mutex_lock(&table_lock);
            thread_used[idx] = false;
            _ = std.c.pthread_mutex_unlock(&table_lock);
            return null;
        };
        _ = std.c.pthread_mutex_lock(&table_lock);
        thread_pool[idx] = h;
        _ = std.c.pthread_mutex_unlock(&table_lock);
        return idx;
    }

    fn joinThread(id: u8) void {
        if (id >= max_slots) return;
        const h_opt: ?std.Thread = blk: {
            _ = std.c.pthread_mutex_lock(&table_lock);
            defer _ = std.c.pthread_mutex_unlock(&table_lock);
            const h = thread_pool[id];
            thread_pool[id] = null;
            break :blk h;
        };
        if (h_opt) |h| h.join();
        _ = std.c.pthread_mutex_lock(&table_lock);
        thread_used[id] = false;
        _ = std.c.pthread_mutex_unlock(&table_lock);
    }
} else struct {};

pub const Mutex = struct {
    inited: bool = false,
    id: u8 = 0,

    pub fn isInit(self: *const Mutex) bool {
        return @atomicLoad(bool, &self.inited, .acquire);
    }

    pub fn init(self: *Mutex, name: []const u8) bool {
        if (active_ops.mutex_init) |f| {
            const ok = f(self, name, true);
            if (ok) @atomicStore(bool, &self.inited, true, .release);
            return ok;
        }
        if (comptime builtin.is_test) {
            @atomicStore(bool, &self.inited, true, .release);
            return true;
        }
        if (comptime use_rtos) {
            const rt = @import("rtos_runtime");
            rt.ensureInit();
            const irq = rt.cfg_mod.enterCritical();
            defer rt.cfg_mod.exitCritical(irq);
            const mtx = rt.rtos.Mutex(rt.compat_cfg).init(&rt.kernel, true) catch return false;
            self.id = mtx.id;
            @atomicStore(bool, &self.inited, true, .release);
            return true;
        }
        if (comptime use_posix) {
            self.id = HostBackend.allocMutex() orelse return false;
            @atomicStore(bool, &self.inited, true, .release);
            return true;
        }
        @atomicStore(bool, &self.inited, true, .release);
        return true;
    }

    pub fn deinit(self: *Mutex) void {
        if (!@atomicLoad(bool, &self.inited, .acquire)) return;
        if (active_ops.mutex_deinit) |f| {
            f(self);
            @atomicStore(bool, &self.inited, false, .release);
            return;
        }
        if (comptime builtin.is_test) {
            @atomicStore(bool, &self.inited, false, .release);
            return;
        }
        if (comptime use_rtos) {
            const rt = @import("rtos_runtime");
            const irq = rt.cfg_mod.enterCritical();
            defer rt.cfg_mod.exitCritical(irq);
            var mtx = rt.rtos.Mutex(rt.compat_cfg){ .kernel = &rt.kernel, .id = self.id };
            mtx.deinit() catch {};
            self.id = 0;
            @atomicStore(bool, &self.inited, false, .release);
            return;
        }
        if (comptime use_posix) {
            HostBackend.freeMutex(self.id);
            self.id = 0;
            @atomicStore(bool, &self.inited, false, .release);
            return;
        }
        @atomicStore(bool, &self.inited, false, .release);
    }

    pub fn lock(self: *Mutex) void {
        if (!@atomicLoad(bool, &self.inited, .acquire)) return;
        if (active_ops.mutex_lock) |f| {
            f(self);
            return;
        }
        if (comptime builtin.is_test) return;
        if (comptime use_rtos) {
            const rt = @import("rtos_runtime");
            if (!rt.kernel_inited or !rt.kernel.started or rt.kernel.currentThread() == null) return;
            var mtx = rt.rtos.Mutex(rt.compat_cfg){ .kernel = &rt.kernel, .id = self.id };
            mtx.lock(rt.cfg_mod.wait_forever) catch {};
            return;
        }
        if (comptime use_posix) {
            HostBackend.lockMutex(self.id);
        }
    }

    pub fn unlock(self: *Mutex) void {
        if (!@atomicLoad(bool, &self.inited, .acquire)) return;
        if (active_ops.mutex_unlock) |f| {
            f(self);
            return;
        }
        if (comptime builtin.is_test) return;
        if (comptime use_rtos) {
            const rt = @import("rtos_runtime");
            if (!rt.kernel_inited or !rt.kernel.started or rt.kernel.currentThread() == null) return;
            var mtx = rt.rtos.Mutex(rt.compat_cfg){ .kernel = &rt.kernel, .id = self.id };
            mtx.unlock() catch {};
            return;
        }
        if (comptime use_posix) {
            HostBackend.unlockMutex(self.id);
        }
    }
};

pub const Thread = struct {
    created: bool = false,
    id: u8 = 0,

    pub fn isCreated(self: *const Thread) bool {
        return @atomicLoad(bool, &self.created, .acquire);
    }

    pub fn spawn(self: *Thread, cfg: ThreadConfig) bool {
        if (active_ops.thread_spawn) |f| {
            const ok = f(self, cfg);
            if (ok) @atomicStore(bool, &self.created, true, .release);
            return ok;
        }
        if (comptime builtin.is_test) {
            @atomicStore(bool, &self.created, true, .release);
            return true;
        }
        if (comptime use_rtos) {
            if (cfg.stack.len < 128) return false;
            const rt = @import("rtos_runtime");
            rt.ensureInit();
            const tid = rt.kernel.createThread(.{
                .name = cfg.name,
                .entry = cfg.entry,
                .arg = cfg.arg,
                .priority = rt.clampPriority(cfg.priority),
                .stack = cfg.stack,
                .time_slice_ticks = 0,
                .auto_start = false,
                .use_fp = true,
            }) catch return false;
            self.id = tid;
            rt.kernel.resumeThread(tid) catch {
                rt.kernel.terminateThread(tid) catch {};
                self.id = 0;
                return false;
            };
            @atomicStore(bool, &self.created, true, .release);
            return true;
        }
        if (comptime use_posix) {
            self.id = HostBackend.spawnThread(cfg.entry, cfg.arg) orelse return false;
            @atomicStore(bool, &self.created, true, .release);
            return true;
        }
        @atomicStore(bool, &self.created, true, .release);
        return true;
    }

    pub fn stop(self: *Thread) void {
        if (!@atomicLoad(bool, &self.created, .acquire)) return;
        if (active_ops.thread_stop) |f| {
            f(self);
            @atomicStore(bool, &self.created, false, .release);
            return;
        }
        if (comptime builtin.is_test) {
            @atomicStore(bool, &self.created, false, .release);
            return;
        }
        if (comptime use_rtos) {
            const rt = @import("rtos_runtime");
            if (rt.kernel_inited and self.id < rt.compat_cfg.max_threads) {
                if (rt.kernel.tcbs[self.id].state != .terminated) {
                    rt.kernel.terminateThread(self.id) catch {};
                }
            }
            self.id = 0;
            @atomicStore(bool, &self.created, false, .release);
            return;
        }
        if (comptime use_posix) {
            HostBackend.joinThread(self.id);
            self.id = 0;
            @atomicStore(bool, &self.created, false, .release);
            return;
        }
        @atomicStore(bool, &self.created, false, .release);
    }
};

pub fn sleepTicks(ticks: u32) void {
    if (active_ops.sleep_ticks) |f| {
        f(ticks);
        return;
    }
    if (comptime builtin.is_test) return;
    if (comptime use_rtos) {
        const rt = @import("rtos_runtime");
        if (rt.kernel_inited and rt.kernel.started) {
            rt.kernel.sleep(ticks) catch {};
        }
        return;
    }
    if (comptime use_posix) {
        const ts = std.c.timespec{
            .sec = @intCast(ticks / 1000),
            .nsec = @intCast(@as(u64, ticks % 1000) * 1_000_000),
        };
        _ = std.c.nanosleep(&ts, null);
    }
}

pub fn sleepMs(ms: u32) void {
    sleepTicks(ms);
}
