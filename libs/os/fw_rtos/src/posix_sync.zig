//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig POSIX host sync, queue, timer, and pool primitives for `posix_runtime`.

const std = @import("std");
const root = @import("posix_runtime.zig");
const c = root.c;
const RuntimeError = root.RuntimeError;

pub const RtMutex = struct {
    active: bool = false,
    owner: ?c.pthread_t = null,
    count: u32 = 0,

    pub fn init(self: *RtMutex, _: bool) RuntimeError!void {
        self.* = .{ .active = true };
    }

    pub fn deinit(self: *RtMutex) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        self.* = .{};
    }

    pub fn lock(self: *RtMutex, wait_opt: u32) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const me = c.pthread_self();
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        const dl = root.deadlineFrom(wait_opt);
        while (true) {
            if (!self.active) return error.InvalidObject;
            if (self.count == 0 or (self.owner != null and self.owner.? == me)) {
                self.owner = me;
                self.count += 1;
                return;
            }
            if (wait_opt == root.wait_none) return error.WouldBlock;
            if (root.timedOut(dl)) return error.Timeout;
            root.lockWait();
        }
    }

    pub fn unlock(self: *RtMutex) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const me = c.pthread_self();
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        if (self.count == 0 or self.owner == null or self.owner.? != me) {
            return error.NotOwned;
        }
        self.count -= 1;
        if (self.count == 0) {
            self.owner = null;
            root.lockNotify();
        }
    }
};

pub const RtSemaphore = struct {
    active: bool = false,
    cnt: u32 = 0,

    pub fn init(self: *RtSemaphore, initial_count: u32) RuntimeError!void {
        self.* = .{ .active = true, .cnt = initial_count };
    }

    pub fn deinit(self: *RtSemaphore) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        self.* = .{};
    }

    pub fn acquire(self: *RtSemaphore, wait_opt: u32) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        const dl = root.deadlineFrom(wait_opt);
        while (true) {
            if (!self.active) return error.InvalidObject;
            if (self.cnt > 0) {
                self.cnt -= 1;
                return;
            }
            if (wait_opt == root.wait_none) return error.WouldBlock;
            if (root.timedOut(dl)) return error.Timeout;
            root.lockWait();
        }
    }

    pub fn release(self: *RtSemaphore) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        self.cnt +|= 1;
        root.lockNotify();
    }

    pub fn ceilingRelease(self: *RtSemaphore, ceiling: u32) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        if (ceiling == 0) return error.InvalidArg;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        if (self.cnt >= ceiling) return error.CeilingExceeded;
        self.cnt += 1;
        root.lockNotify();
    }

    pub fn count(self: *const RtSemaphore) RuntimeError!u32 {
        if (!self.active) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        return self.cnt;
    }
};

pub const EventFlagsMode = enum {
    or_keep,
    or_clear,
    and_keep,
    and_clear,
};

pub const RtEventFlags = struct {
    active: bool = false,
    bits: u32 = 0,

    pub fn init(self: *RtEventFlags) RuntimeError!void {
        self.* = .{ .active = true, .bits = 0 };
    }

    pub fn deinit(self: *RtEventFlags) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        self.* = .{};
    }

    pub fn set(self: *RtEventFlags, flags: u32, clear_mask: bool) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        if (clear_mask) self.bits &= flags else self.bits |= flags;
        root.lockNotify();
    }

    pub fn get(self: *RtEventFlags, requested: u32, mode: EventFlagsMode, wait_opt: u32) RuntimeError!u32 {
        if (!self.active) return error.InvalidObject;
        const wait_all = (mode == .and_keep or mode == .and_clear);
        const clear = (mode == .or_clear or mode == .and_clear);
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        const dl = root.deadlineFrom(wait_opt);
        while (true) {
            if (!self.active) return error.InvalidObject;
            const matched = if (wait_all) (self.bits & requested) == requested else (self.bits & requested) != 0;
            if (matched) {
                const got = self.bits;
                if (clear) self.bits &= ~requested;
                return got;
            }
            if (wait_opt == root.wait_none) return error.WouldBlock;
            if (root.timedOut(dl)) return error.Timeout;
            root.lockWait();
        }
    }
};

pub const RtQueueInfo = struct {
    enqueued: u32 = 0,
    available: u32 = 0,
    capacity: u32 = 0,
};

pub const RtQueue = struct {
    active: bool = false,
    msg_bytes: usize = 0,
    capacity: u32 = 0,
    enqueued: u32 = 0,
    read_idx: u32 = 0,
    write_idx: u32 = 0,
    storage: ?[*]u8 = null,

    pub fn init(self: *RtQueue, msg_words: u32, storage: []u8) RuntimeError!void {
        if (msg_words == 0 or msg_words > 16) return error.InvalidArg;
        const mb: usize = @as(usize, msg_words) * 4;
        if (storage.len < mb) return error.InvalidBuffer;
        self.* = .{
            .active = true,
            .msg_bytes = mb,
            .capacity = @intCast(storage.len / mb),
            .enqueued = 0,
            .read_idx = 0,
            .write_idx = 0,
            .storage = storage.ptr,
        };
    }

    pub fn deinit(self: *RtQueue) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        self.* = .{};
        root.lockNotify();
    }

    fn sendInternal(self: *RtQueue, src: []const u8, wait_opt: u32, front: bool) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        if (src.len < self.msg_bytes) return error.InvalidArg;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        const dl = root.deadlineFrom(wait_opt);
        while (self.enqueued >= self.capacity) {
            if (!self.active) return error.InvalidObject;
            if (wait_opt == root.wait_none or root.timedOut(dl)) return error.QueueFull;
            root.lockWait();
        }
        const idx = if (front) blk: {
            self.read_idx = if (self.read_idx == 0) self.capacity - 1 else self.read_idx - 1;
            break :blk self.read_idx;
        } else blk: {
            const cur = self.write_idx;
            self.write_idx = (self.write_idx + 1) % self.capacity;
            break :blk cur;
        };
        const dst = self.storage.? + @as(usize, idx) * self.msg_bytes;
        @memcpy(dst[0..self.msg_bytes], src[0..self.msg_bytes]);
        self.enqueued += 1;
        root.lockNotify();
    }

    pub fn send(self: *RtQueue, src: []const u8, wait_opt: u32) RuntimeError!void {
        return self.sendInternal(src, wait_opt, false);
    }

    pub fn sendFront(self: *RtQueue, src: []const u8, wait_opt: u32) RuntimeError!void {
        return self.sendInternal(src, wait_opt, true);
    }

    pub fn receive(self: *RtQueue, dst: []u8, wait_opt: u32) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        if (dst.len < self.msg_bytes) return error.InvalidArg;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        const dl = root.deadlineFrom(wait_opt);
        while (self.enqueued == 0) {
            if (!self.active) return error.InvalidObject;
            if (wait_opt == root.wait_none or root.timedOut(dl)) return error.QueueEmpty;
            root.lockWait();
        }
        const src = self.storage.? + @as(usize, self.read_idx) * self.msg_bytes;
        @memcpy(dst[0..self.msg_bytes], src[0..self.msg_bytes]);
        self.read_idx = (self.read_idx + 1) % self.capacity;
        self.enqueued -= 1;
        root.lockNotify();
    }

    pub fn flush(self: *RtQueue) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        self.read_idx = 0;
        self.write_idx = 0;
        self.enqueued = 0;
        root.lockNotify();
    }

    pub fn info(self: *const RtQueue) RuntimeError!RtQueueInfo {
        if (!self.active) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        return .{
            .enqueued = self.enqueued,
            .available = self.capacity - self.enqueued,
            .capacity = self.capacity,
        };
    }
};

const max_timers: usize = 32;
const TimerSlot = struct {
    in_use: bool = false,
    running: bool = false,
    remaining: u32 = 0,
    reschedule: u32 = 0,
    cb: ?root.TimerCallback = null,
    param: usize = 0,
};

var timer_slots: [max_timers]TimerSlot = @splat(.{});

pub fn tickTimersLocked() void {
    const Due = struct { cb: root.TimerCallback, param: usize };
    var due: [max_timers]Due = undefined;
    var due_n: usize = 0;
    for (&timer_slots) |*slot| {
        if (!slot.in_use or !slot.running) continue;
        if (slot.remaining > 0) slot.remaining -= 1;
        if (slot.remaining == 0) {
            if (slot.reschedule != 0) {
                slot.remaining = slot.reschedule;
            } else {
                slot.running = false;
            }
            if (slot.cb) |f| {
                due[due_n] = .{ .cb = f, .param = slot.param };
                due_n += 1;
            }
        }
    }
    if (due_n > 0) {
        root.lockRestore(0);
        for (due[0..due_n]) |d| d.cb(d.param);
        _ = root.lockAcquire();
    }
}

pub const RtTimer = struct {
    active: bool = false,
    slot: usize = 0,

    pub fn init(
        self: *RtTimer,
        cb: root.TimerCallback,
        param: usize,
        initial_ticks: u32,
        reschedule_ticks: u32,
        auto_activate: bool,
    ) RuntimeError!void {
        if (initial_ticks == 0) return error.InvalidArg;
        root.ensureTickThread();
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        for (&timer_slots, 0..) |*slot, i| {
            if (!slot.in_use) {
                slot.* = .{
                    .in_use = true,
                    .running = auto_activate,
                    .remaining = initial_ticks,
                    .reschedule = reschedule_ticks,
                    .cb = cb,
                    .param = param,
                };
                self.* = .{ .active = true, .slot = i };
                return;
            }
        }
        return error.OutOfSlots;
    }

    pub fn deinit(self: *RtTimer) RuntimeError!void {
        if (!self.active or self.slot >= max_timers) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        timer_slots[self.slot] = .{};
        self.* = .{};
    }

    pub fn activate(self: *RtTimer) RuntimeError!void {
        if (!self.active or self.slot >= max_timers) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        timer_slots[self.slot].running = true;
    }

    pub fn deactivate(self: *RtTimer) RuntimeError!void {
        if (!self.active or self.slot >= max_timers) return error.InvalidObject;
        const prev = root.lockAcquire();
        defer root.lockRestore(prev);
        timer_slots[self.slot].running = false;
    }
};

pub const BytePoolInfo = struct {
    available: usize = 0,
    fragments: u32 = 0,
};

pub const BytePool = struct {
    active: bool = false,
    size: usize = 0,

    pub fn init(self: *BytePool, storage: []u8) RuntimeError!void {
        if (storage.len == 0) return error.InvalidBuffer;
        self.* = .{ .active = true, .size = storage.len };
    }

    pub fn deinit(self: *BytePool) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        self.* = .{};
    }

    pub fn allocate(self: *BytePool, bytes: usize) RuntimeError!*anyopaque {
        if (!self.active) return error.InvalidObject;
        if (bytes == 0) return error.InvalidArg;
        return c.malloc(bytes) orelse return error.OutOfMemory;
    }

    pub fn release(ptr: *anyopaque) RuntimeError!void {
        c.free(ptr);
    }

    pub fn info(self: *const BytePool) RuntimeError!BytePoolInfo {
        if (!self.active) return error.InvalidObject;
        return .{ .available = self.size, .fragments = 1 };
    }
};

pub const BlockPoolInfo = struct {
    available: u32 = 0,
    total: u32 = 0,
};

pub const BlockPool = struct {
    active: bool = false,
    block_size: usize = 0,
    total: u32 = 0,

    pub fn init(self: *BlockPool, block_size: usize, storage: []u8) RuntimeError!void {
        if (block_size == 0 or storage.len < block_size) return error.InvalidBuffer;
        self.* = .{ .active = true, .block_size = block_size, .total = @intCast(storage.len / block_size) };
    }

    pub fn deinit(self: *BlockPool) RuntimeError!void {
        if (!self.active) return error.InvalidObject;
        self.* = .{};
    }

    pub fn allocate(self: *BlockPool) RuntimeError!*anyopaque {
        if (!self.active) return error.InvalidObject;
        return c.malloc(self.block_size) orelse return error.OutOfMemory;
    }

    pub fn release(ptr: *anyopaque) RuntimeError!void {
        c.free(ptr);
    }

    pub fn info(self: *const BlockPool) RuntimeError!BlockPoolInfo {
        if (!self.active) return error.InvalidObject;
        return .{ .available = self.total, .total = self.total };
    }
};
