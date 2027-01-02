//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig `fw_rtos` runtime sync, queue, and timer handles (`rtos_runtime`).

const std = @import("std");
const root = @import("runtime.zig");
const cfg_mod = root.cfg_mod;
const rtos = root.rtos;

pub const RuntimeError = error{
    InvalidObject,
    InvalidArg,
    InvalidBuffer,
    InvalidPointer,
    OutOfSlots,
    OutOfMemory,
    WouldBlock,
    Timeout,
    NotOwned,
    Busy,
    CeilingExceeded,
    QueueEmpty,
    QueueFull,
    CallerError,
};

const mutex_magic: u32 = 0x4D55_5458;
const sem_magic: u32 = 0x5345_4D41;
const flags_magic: u32 = 0x4556_4647;
const queue_magic: u32 = 0x5155_4555;
const timer_magic: u32 = 0x5449_4D52;

fn allocSlot(used: []bool) ?usize {
    for (used, 0..) |*u, i| {
        if (!u.*) {
            u.* = true;
            return i;
        }
    }
    return null;
}

/// Native `fw_rtos` recursive mutex handle (priority-inheritance capable).
pub const RtMutex = struct {
    magic: u32 = 0,
    slot: u16 = 0,
    ownership_count: u32 = 0,
    priority_inherit: bool = true,

    pub fn isActive(self: *const RtMutex) bool {
        return self.magic == mutex_magic and self.slot < root.runtime_cfg.max_mutexes and root.mutex_used[self.slot];
    }

    pub fn init(self: *RtMutex, priority_inherit: bool) RuntimeError!void {
        root.ensureInit();
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const slot = allocSlot(&root.mutex_used) orelse return error.OutOfSlots;
        root.mutex_objs[slot] = rtos.Mutex(root.runtime_cfg).init(&root.kernel, true) catch {
            root.mutex_used[slot] = false;
            return error.OutOfSlots;
        };
        self.* = .{
            .magic = mutex_magic,
            .slot = @intCast(slot),
            .ownership_count = 0,
            .priority_inherit = priority_inherit,
        };
    }

    pub fn deinit(self: *RtMutex) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        if (self.ownership_count > 0) return error.Busy;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        root.mutex_objs[self.slot].deinit() catch return error.Busy;
        root.mutex_used[self.slot] = false;
        self.* = .{};
    }

    pub fn lock(self: *RtMutex, wait_opt: u32) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        if (!root.kernel.started or root.kernel.currentThread() == null) {
            self.ownership_count += 1;
            return;
        }
        root.mutex_objs[self.slot].lock(root.waitTicks(wait_opt)) catch |err| return switch (err) {
            error.TimedOut => error.Timeout,
            error.WouldBlock => error.WouldBlock,
            else => error.InvalidObject,
        };
        self.ownership_count += 1;
    }

    pub fn unlock(self: *RtMutex) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        if (self.ownership_count == 0) return error.NotOwned;
        if (!root.kernel.started or root.kernel.currentThread() == null) {
            self.ownership_count -= 1;
            return;
        }
        root.mutex_objs[self.slot].unlock() catch |err| return switch (err) {
            error.NotOwner => error.NotOwned,
            else => error.InvalidObject,
        };
        self.ownership_count -= 1;
    }
};

/// Native `fw_rtos` counting semaphore handle.
pub const RtSemaphore = struct {
    magic: u32 = 0,
    slot: u16 = 0,

    pub fn isActive(self: *const RtSemaphore) bool {
        return self.magic == sem_magic and self.slot < root.max_sems and root.sem_used[self.slot];
    }

    pub fn init(self: *RtSemaphore, initial_count: u32) RuntimeError!void {
        root.ensureInit();
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const slot = allocSlot(&root.sem_used) orelse return error.OutOfSlots;
        root.sem_objs[slot] = root.Sem.init(&root.kernel, initial_count, std.math.maxInt(u32)) catch {
            root.sem_used[slot] = false;
            return error.OutOfSlots;
        };
        self.* = .{ .magic = sem_magic, .slot = @intCast(slot) };
    }

    pub fn deinit(self: *RtSemaphore) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        root.sem_objs[self.slot].deinit() catch return error.Busy;
        root.sem_used[self.slot] = false;
        self.* = .{};
    }

    pub fn acquire(self: *RtSemaphore, wait_opt: u32) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const ticks = root.waitTicks(wait_opt);
        if (!root.kernel.started or root.kernel.currentThread() == null or ticks == cfg_mod.no_wait) {
            root.sem_objs[self.slot].tryAcquire() catch return error.WouldBlock;
            return;
        }
        root.sem_objs[self.slot].acquire(ticks) catch |err| return switch (err) {
            error.TimedOut => error.Timeout,
            error.WouldBlock => error.WouldBlock,
            else => error.InvalidObject,
        };
    }

    pub fn release(self: *RtSemaphore) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        root.sem_objs[self.slot].release() catch return error.CeilingExceeded;
    }

    pub fn ceilingRelease(self: *RtSemaphore, ceiling: u32) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        if (ceiling == 0) return error.InvalidArg;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        if (root.sem_objs[self.slot].count() >= ceiling) return error.CeilingExceeded;
        root.sem_objs[self.slot].release() catch return error.CeilingExceeded;
    }

    pub fn count(self: *const RtSemaphore) RuntimeError!u32 {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        return root.sem_objs[self.slot].count();
    }
};

pub const EventFlagsMode = enum {
    or_keep,
    or_clear,
    and_keep,
    and_clear,
};

/// Native `fw_rtos` 32-bit event-flags group handle.
pub const RtEventFlags = struct {
    magic: u32 = 0,
    slot: u16 = 0,

    pub fn isActive(self: *const RtEventFlags) bool {
        return self.magic == flags_magic and self.slot < root.max_flags and root.flag_used[self.slot];
    }

    pub fn init(self: *RtEventFlags) RuntimeError!void {
        root.ensureInit();
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const slot = allocSlot(&root.flag_used) orelse return error.OutOfSlots;
        root.flag_objs[slot] = root.EvFlags.init(&root.kernel, 0);
        self.* = .{ .magic = flags_magic, .slot = @intCast(slot) };
    }

    pub fn deinit(self: *RtEventFlags) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        root.flag_used[self.slot] = false;
        self.* = .{};
    }

    pub fn set(self: *RtEventFlags, flags: u32, clear_mask: bool) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        if (clear_mask) {
            root.flag_objs[self.slot].clear(~flags);
        } else {
            _ = root.flag_objs[self.slot].set(flags);
        }
    }

    pub fn get(self: *RtEventFlags, requested: u32, mode: EventFlagsMode, wait_opt: u32) RuntimeError!u32 {
        if (!self.isActive()) return error.InvalidObject;
        if (requested == 0) return root.flag_objs[self.slot].get();
        const wait_mode: rtos.sync.EventWaitMode = if (mode == .and_keep or mode == .and_clear) .all else .any;
        const clear = (mode == .or_clear or mode == .and_clear);
        const ticks = root.waitTicks(wait_opt);
        if (!root.kernel.started or root.kernel.currentThread() == null or ticks == cfg_mod.no_wait) {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            const cur = root.flag_objs[self.slot].get();
            _ = root.flag_objs[self.slot].tryWait(requested, wait_mode, clear) catch return error.WouldBlock;
            return cur;
        }
        return root.flag_objs[self.slot].wait(requested, wait_mode, clear, ticks) catch |err| switch (err) {
            error.TimedOut => error.Timeout,
            else => error.WouldBlock,
        };
    }
};

pub const RtQueueInfo = struct {
    enqueued: u32 = 0,
    available: u32 = 0,
    capacity: u32 = 0,
};

/// Native `fw_rtos` bounded fixed-word message queue handle.
pub const RtQueue = struct {
    magic: u32 = 0,
    slot: u16 = 0,

    pub fn isActive(self: *const RtQueue) bool {
        return self.magic == queue_magic and self.slot < root.max_queues and root.queue_objs[self.slot].in_use;
    }

    pub fn init(self: *RtQueue, msg_words: u32, storage: []u8) RuntimeError!void {
        root.ensureInit();
        if (msg_words == 0 or msg_words > 16) return error.InvalidArg;
        if ((@intFromPtr(storage.ptr) % @alignOf(u32)) != 0) return error.InvalidBuffer;
        const msg_bytes: usize = @as(usize, msg_words) * 4;
        if (storage.len < msg_bytes) return error.InvalidBuffer;
        const cap: u32 = @intCast(storage.len / msg_bytes);

        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        for (&root.queue_objs, 0..) |*slot, i| {
            if (!slot.in_use) {
                slot.* = .{
                    .in_use = true,
                    .msg_words = msg_words,
                    .capacity = cap,
                    .enqueued = 0,
                    .read_idx = 0,
                    .write_idx = 0,
                    .storage = storage.ptr,
                };
                self.* = .{ .magic = queue_magic, .slot = @intCast(i) };
                return;
            }
        }
        return error.OutOfSlots;
    }

    pub fn deinit(self: *RtQueue) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const s = &root.queue_objs[self.slot];
        while (root.kernel.wakeOneFrom(&s.send_wait_head, .aborted) != null) {}
        while (root.kernel.wakeOneFrom(&s.recv_wait_head, .aborted) != null) {}
        s.* = .{};
        self.* = .{};
    }

    fn sendInternal(self: *RtQueue, src: []const u8, wait_opt: u32, front: bool) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const s = &root.queue_objs[self.slot];
        const msg_bytes: usize = @as(usize, s.msg_words) * 4;
        if (src.len < msg_bytes) return error.InvalidArg;
        const wait_ticks = root.waitTicks(wait_opt);
        var deadline: ?u64 = null;

        while (true) {
            const irq = cfg_mod.enterCritical();
            if (!s.in_use) {
                cfg_mod.exitCritical(irq);
                return error.InvalidObject;
            }
            if (s.enqueued < s.capacity) {
                const idx = if (front) blk: {
                    s.read_idx = if (s.read_idx == 0) s.capacity - 1 else s.read_idx - 1;
                    break :blk s.read_idx;
                } else blk: {
                    const cur = s.write_idx;
                    s.write_idx = (s.write_idx + 1) % s.capacity;
                    break :blk cur;
                };
                const dst = s.storage.? + @as(usize, idx) * msg_bytes;
                @memcpy(dst[0..msg_bytes], src[0..msg_bytes]);
                s.enqueued += 1;
                _ = root.kernel.wakeOneFrom(&s.recv_wait_head, .ok);
                cfg_mod.exitCritical(irq);
                return;
            }
            if (irq != 0 or wait_ticks == cfg_mod.no_wait or !root.kernel.started or root.kernel.currentThread() == null) {
                cfg_mod.exitCritical(irq);
                return error.QueueFull;
            }
            const tid = root.kernel.currentThread().?;
            const wait_rem: u32 = if (wait_ticks == cfg_mod.wait_forever)
                cfg_mod.wait_forever
            else blk: {
                const dl = deadline orelse dblk: {
                    const d = root.kernel.ticks + @as(u64, wait_ticks);
                    deadline = d;
                    break :dblk d;
                };
                if (root.kernel.ticks >= dl) {
                    cfg_mod.exitCritical(irq);
                    return error.QueueFull;
                }
                break :blk @intCast(dl - root.kernel.ticks);
            };
            root.kernel.blockCurrentOn(.blocked_queue_send, &s.send_wait_head, wait_rem) catch {
                cfg_mod.exitCritical(irq);
                return error.QueueFull;
            };
            cfg_mod.exitCritical(irq);
            if (root.kernel.pend_switch_hook == null) return error.QueueFull;
            const wr = root.kernel.tcbs[tid].wait_result;
            if (wr == .timed_out or wr == .aborted or wr == .none) return error.QueueFull;
        }
    }

    pub fn send(self: *RtQueue, src: []const u8, wait_opt: u32) RuntimeError!void {
        return self.sendInternal(src, wait_opt, false);
    }

    pub fn sendFront(self: *RtQueue, src: []const u8, wait_opt: u32) RuntimeError!void {
        return self.sendInternal(src, wait_opt, true);
    }

    pub fn receive(self: *RtQueue, dst: []u8, wait_opt: u32) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const s = &root.queue_objs[self.slot];
        const msg_bytes: usize = @as(usize, s.msg_words) * 4;
        if (dst.len < msg_bytes) return error.InvalidArg;
        const wait_ticks = root.waitTicks(wait_opt);
        var deadline: ?u64 = null;

        while (true) {
            const irq = cfg_mod.enterCritical();
            if (!s.in_use) {
                cfg_mod.exitCritical(irq);
                return error.InvalidObject;
            }
            if (s.enqueued > 0) {
                const src = s.storage.? + @as(usize, s.read_idx) * msg_bytes;
                @memcpy(dst[0..msg_bytes], src[0..msg_bytes]);
                s.read_idx = (s.read_idx + 1) % s.capacity;
                s.enqueued -= 1;
                _ = root.kernel.wakeOneFrom(&s.send_wait_head, .ok);
                cfg_mod.exitCritical(irq);
                return;
            }
            if (irq != 0 or wait_ticks == cfg_mod.no_wait or !root.kernel.started or root.kernel.currentThread() == null) {
                cfg_mod.exitCritical(irq);
                return error.QueueEmpty;
            }
            const tid = root.kernel.currentThread().?;
            const wait_rem: u32 = if (wait_ticks == cfg_mod.wait_forever)
                cfg_mod.wait_forever
            else blk: {
                const dl = deadline orelse dblk: {
                    const d = root.kernel.ticks + @as(u64, wait_ticks);
                    deadline = d;
                    break :dblk d;
                };
                if (root.kernel.ticks >= dl) {
                    cfg_mod.exitCritical(irq);
                    return error.QueueEmpty;
                }
                break :blk @intCast(dl - root.kernel.ticks);
            };
            root.kernel.blockCurrentOn(.blocked_queue_recv, &s.recv_wait_head, wait_rem) catch {
                cfg_mod.exitCritical(irq);
                return error.QueueEmpty;
            };
            cfg_mod.exitCritical(irq);
            if (root.kernel.pend_switch_hook == null) return error.QueueEmpty;
            const wr = root.kernel.tcbs[tid].wait_result;
            if (wr == .timed_out or wr == .aborted or wr == .none) return error.QueueEmpty;
        }
    }

    pub fn flush(self: *RtQueue) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const s = &root.queue_objs[self.slot];
        s.read_idx = 0;
        s.write_idx = 0;
        s.enqueued = 0;
        while (root.kernel.wakeOneFrom(&s.send_wait_head, .ok) != null) {}
    }

    pub fn info(self: *const RtQueue) RuntimeError!RtQueueInfo {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const s = &root.queue_objs[self.slot];
        return .{
            .enqueued = s.enqueued,
            .available = s.capacity - s.enqueued,
            .capacity = s.capacity,
        };
    }
};

/// Native `fw_rtos` software timer handle.
pub const RtTimer = struct {
    magic: u32 = 0,
    slot: u16 = 0,

    pub fn isActive(self: *const RtTimer) bool {
        return self.magic == timer_magic and self.slot < root.max_timers and root.timer_objs[self.slot].in_use;
    }

    pub fn init(
        self: *RtTimer,
        cb: root.TimerCallback,
        param: usize,
        initial_ticks: u32,
        reschedule_ticks: u32,
        auto_activate: bool,
    ) RuntimeError!void {
        root.ensureInit();
        if (initial_ticks == 0) return error.InvalidArg;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        for (&root.timer_objs, 0..) |*slot, i| {
            if (!slot.in_use) {
                slot.* = .{
                    .in_use = true,
                    .active = false,
                    .remaining = initial_ticks,
                    .reschedule = reschedule_ticks,
                    .cb = cb,
                    .param = param,
                };
                if (auto_activate) root.setTimerActive(slot, true);
                self.* = .{ .magic = timer_magic, .slot = @intCast(i) };
                return;
            }
        }
        return error.OutOfSlots;
    }

    pub fn deinit(self: *RtTimer) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const slot = &root.timer_objs[self.slot];
        root.setTimerActive(slot, false);
        slot.* = .{};
        self.* = .{};
    }

    pub fn activate(self: *RtTimer) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const slot = &root.timer_objs[self.slot];
        if (slot.remaining == 0) return error.InvalidArg;
        root.setTimerActive(slot, true);
    }

    pub fn deactivate(self: *RtTimer) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        root.setTimerActive(&root.timer_objs[self.slot], false);
    }

    pub fn change(self: *RtTimer, initial_ticks: u32, reschedule_ticks: u32) RuntimeError!void {
        if (!self.isActive()) return error.InvalidObject;
        if (initial_ticks == 0) return error.InvalidArg;
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        const slot = &root.timer_objs[self.slot];
        slot.remaining = initial_ticks;
        slot.reschedule = reschedule_ticks;
    }
};
