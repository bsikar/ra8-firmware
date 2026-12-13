//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static, zero-allocation synchronization primitives (`RA8FW-1619`):
//! - `Mutex`: priority inheritance (including transitive & multi-mutex release)
//! - `Semaphore`: counting semaphore with priority-ordered waiters + ISR release
//! - `EventFlags`: 32-bit flag group supporting ANY/ALL + auto-clear
//! - `BoundedQueue`: fixed-capacity generic ring buffer with blocking send/recv

const cfg_mod = @import("config.zig");
const sched_mod = @import("scheduler.zig");

pub const KernelConfig = cfg_mod.KernelConfig;
pub const ThreadId = cfg_mod.ThreadId;
pub const MutexId = cfg_mod.MutexId;
pub const RtosError = cfg_mod.RtosError;
pub const invalid_tid = cfg_mod.invalid_tid;

/// Priority-inheriting mutex bound to a `Kernel(cfg)` instance.
pub fn Mutex(comptime cfg: KernelConfig) type {
    const KernelType = sched_mod.Kernel(cfg);
    return struct {
        const Self = @This();

        kernel: *KernelType,
        id: MutexId,

        pub fn init(kernel: *KernelType, recursive: bool) RtosError!Self {
            const id = try kernel.allocMutex(recursive);
            return .{ .kernel = kernel, .id = id };
        }

        pub fn tryLock(self: *Self) RtosError!void {
            return self.kernel.lockMutex(self.id, cfg_mod.no_wait);
        }

        pub fn lock(self: *Self, timeout_ticks: u32) RtosError!void {
            return self.kernel.lockMutex(self.id, timeout_ticks);
        }

        pub fn unlock(self: *Self) RtosError!void {
            return self.kernel.unlockMutex(self.id);
        }

        pub fn owner(self: *const Self) ?ThreadId {
            const own = self.kernel.mutexes[self.id].owner;
            return if (own == invalid_tid) null else own;
        }

        pub fn lockCount(self: *const Self) u32 {
            return self.kernel.mutexes[self.id].lock_count;
        }
    };
}

/// Counting semaphore with priority-ordered blocking waiters.
pub fn Semaphore(comptime cfg: KernelConfig) type {
    const KernelType = sched_mod.Kernel(cfg);
    return struct {
        const Self = @This();

        kernel: *KernelType,
        count_val: u32,
        max_count: u32,
        wait_head: ThreadId = invalid_tid,

        pub fn init(kernel: *KernelType, initial_count: u32, max_count: u32) RtosError!Self {
            if (max_count == 0 or initial_count > max_count) return RtosError.InvalidArg;
            return .{
                .kernel = kernel,
                .count_val = initial_count,
                .max_count = max_count,
            };
        }

        pub fn count(self: *const Self) u32 {
            return self.count_val;
        }

        pub fn tryAcquire(self: *Self) RtosError!void {
            if (self.count_val > 0) {
                self.count_val -= 1;
                return;
            }
            return RtosError.WouldBlock;
        }

        pub fn acquire(self: *Self, timeout_ticks: u32) RtosError!void {
            if (self.count_val > 0) {
                self.count_val -= 1;
                return;
            }
            try self.kernel.blockCurrentOn(.blocked_semaphore, &self.wait_head, timeout_ticks);
        }

        pub fn release(self: *Self) RtosError!void {
            if (self.wait_head != invalid_tid) {
                _ = self.kernel.wakeOneFrom(&self.wait_head, .ok);
                return;
            }
            if (self.count_val >= self.max_count) return RtosError.OutOfRange;
            self.count_val += 1;
        }

        /// ISR-safe release: wakes highest-priority waiter without blocking.
        pub fn releaseFromIsr(self: *Self) RtosError!void {
            self.kernel.enterIsr();
            defer self.kernel.exitIsr();
            return self.release();
        }
    };
}

pub const EventWaitMode = enum(u8) {
    any = 0,
    all = 1,
};

/// 32-bit event flag group with deterministic priority-ordered wakeups.
pub fn EventFlags(comptime cfg: KernelConfig) type {
    const KernelType = sched_mod.Kernel(cfg);
    return struct {
        const Self = @This();

        kernel: *KernelType,
        flags: u32 = 0,
        wait_head: ThreadId = invalid_tid,

        pub fn init(kernel: *KernelType, initial_flags: u32) Self {
            return .{
                .kernel = kernel,
                .flags = initial_flags,
            };
        }

        pub fn get(self: *const Self) u32 {
            return self.flags;
        }

        pub fn clear(self: *Self, mask: u32) void {
            self.flags &= ~mask;
        }

        pub fn tryWait(self: *Self, mask: u32, mode: EventWaitMode, auto_clear: bool) RtosError!u32 {
            if (mask == 0) return RtosError.InvalidArg;
            if (!matches(self.flags, mask, mode)) return RtosError.WouldBlock;
            const matched = self.flags & mask;
            if (auto_clear) {
                self.flags &= ~matched;
            }
            return matched;
        }

        pub fn wait(
            self: *Self,
            mask: u32,
            mode: EventWaitMode,
            auto_clear: bool,
            timeout_ticks: u32,
        ) RtosError!u32 {
            if (mask == 0) return RtosError.InvalidArg;
            if (matches(self.flags, mask, mode)) {
                const matched = self.flags & mask;
                if (auto_clear) {
                    self.flags &= ~matched;
                }
                return matched;
            }
            if (timeout_ticks == cfg_mod.no_wait) return RtosError.WouldBlock;

            const tid = self.kernel.currentThread() orelse return RtosError.NotStarted;
            const tcb = &self.kernel.tcbs[tid];
            tcb.wait_event_mask = mask;
            tcb.wait_event_all = (mode == .all);
            tcb.wait_event_clear = auto_clear;
            tcb.wait_event_matched = 0;

            try self.kernel.blockCurrentOn(.blocked_event_flags, &self.wait_head, timeout_ticks);
            return 0;
        }

        pub fn set(self: *Self, mask: u32) u32 {
            self.flags |= mask;
            var woken: u32 = 0;

            self.kernel.lockPreemption();
            defer self.kernel.unlockPreemption();

            var cur = self.wait_head;
            while (cur != invalid_tid) {
                const next = self.kernel.tcbs[cur].wait_next;
                const tcb = &self.kernel.tcbs[cur];
                const mode: EventWaitMode = if (tcb.wait_event_all) .all else .any;
                if (matches(self.flags, tcb.wait_event_mask, mode)) {
                    const matched = self.flags & tcb.wait_event_mask;
                    tcb.wait_event_matched = matched;
                    if (tcb.wait_event_clear) {
                        self.flags &= ~matched;
                    }
                    self.kernel.wakeSpecificFrom(&self.wait_head, cur, .ok);
                    woken += 1;
                }
                cur = next;
            }
            return woken;
        }

        fn matches(current_flags: u32, mask: u32, mode: EventWaitMode) bool {
            return switch (mode) {
                .any => (current_flags & mask) != 0,
                .all => (current_flags & mask) == mask,
            };
        }
    };
}

/// Static fixed-capacity FIFO message queue with priority-ordered blocking
/// senders and receivers. Zero heap allocation.
pub fn BoundedQueue(comptime cfg: KernelConfig, comptime T: type, comptime capacity: usize) type {
    if (capacity == 0) @compileError("BoundedQueue capacity must be > 0");
    const KernelType = sched_mod.Kernel(cfg);

    return struct {
        const Self = @This();

        kernel: *KernelType,
        buf: [capacity]T = undefined,
        head: usize = 0,
        tail: usize = 0,
        count_val: usize = 0,
        send_wait_head: ThreadId = invalid_tid,
        recv_wait_head: ThreadId = invalid_tid,

        pub fn init(kernel: *KernelType) Self {
            return .{ .kernel = kernel };
        }

        pub fn len(self: *const Self) usize {
            return self.count_val;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.count_val == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.count_val == capacity;
        }

        pub fn peek(self: *const Self) ?T {
            if (self.count_val == 0) return null;
            return self.buf[self.head];
        }

        pub fn trySend(self: *Self, item: T) RtosError!void {
            if (self.count_val >= capacity) return RtosError.QueueFull;
            self.pushRing(item);
            if (self.recv_wait_head != invalid_tid) {
                _ = self.kernel.wakeOneFrom(&self.recv_wait_head, .ok);
            }
        }

        pub fn sendFromIsr(self: *Self, item: T) RtosError!void {
            self.kernel.enterIsr();
            defer self.kernel.exitIsr();
            return self.trySend(item);
        }

        pub fn send(self: *Self, item: T, timeout_ticks: u32) RtosError!void {
            if (self.count_val < capacity) {
                return self.trySend(item);
            }
            if (timeout_ticks == cfg_mod.no_wait) return RtosError.QueueFull;
            try self.kernel.blockCurrentOn(.blocked_queue_send, &self.send_wait_head, timeout_ticks);
        }

        pub fn tryRecv(self: *Self) RtosError!T {
            if (self.count_val == 0) return RtosError.QueueEmpty;
            const item = self.popRing();
            if (self.send_wait_head != invalid_tid) {
                _ = self.kernel.wakeOneFrom(&self.send_wait_head, .ok);
            }
            return item;
        }

        pub fn recv(self: *Self, timeout_ticks: u32) RtosError!?T {
            if (self.count_val > 0) {
                return try self.tryRecv();
            }
            if (timeout_ticks == cfg_mod.no_wait) return RtosError.QueueEmpty;
            try self.kernel.blockCurrentOn(.blocked_queue_recv, &self.recv_wait_head, timeout_ticks);
            return null;
        }

        fn pushRing(self: *Self, item: T) void {
            self.buf[self.tail] = item;
            self.tail = (self.tail + 1) % capacity;
            self.count_val += 1;
        }

        fn popRing(self: *Self) T {
            const item = self.buf[self.head];
            self.head = (self.head + 1) % capacity;
            self.count_val -= 1;
            return item;
        }
    };
}
