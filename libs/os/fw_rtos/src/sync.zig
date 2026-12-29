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

const KernelConfig = cfg_mod.KernelConfig;
const ThreadId = cfg_mod.ThreadId;
const MutexId = cfg_mod.MutexId;
const RtosError = cfg_mod.RtosError;
const invalid_tid = cfg_mod.invalid_tid;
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

        pub fn deinit(self: *Self) RtosError!void {
            return self.kernel.deinitMutex(self.id);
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

        pub fn deinit(self: *Self) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (self.wait_head != invalid_tid) return RtosError.WouldBlock;
            self.count_val = 0;
        }

        pub fn tryAcquire(self: *Self) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (self.count_val > 0) {
                self.count_val -= 1;
                return;
            }
            return RtosError.WouldBlock;
        }

        pub fn acquire(self: *Self, timeout_ticks: u32) RtosError!void {
            const irq = cfg_mod.enterCritical();
            if (self.count_val > 0) {
                self.count_val -= 1;
                cfg_mod.exitCritical(irq);
                return;
            }
            const tid = self.kernel.currentThread() orelse {
                cfg_mod.exitCritical(irq);
                return RtosError.NotStarted;
            };
            if (self.kernel.pend_switch_hook != null and irq != 0 and timeout_ticks != cfg_mod.no_wait) {
                cfg_mod.exitCritical(irq);
                return RtosError.InvalidState;
            }
            self.kernel.blockCurrentOn(.blocked_semaphore, &self.wait_head, timeout_ticks) catch |err| {
                cfg_mod.exitCritical(irq);
                return err;
            };
            cfg_mod.exitCritical(irq);

            if (self.kernel.pend_switch_hook != null) {
                const wr = self.kernel.tcbs[tid].wait_result;
                if (wr == .timed_out) return RtosError.TimedOut;
                if (wr == .aborted) return RtosError.WaitAborted;
                if (wr == .none) return RtosError.InvalidState;
            }
        }

        pub fn release(self: *Self) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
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
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            return self.flags;
        }

        pub fn clear(self: *Self, mask: u32) void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            self.flags &= ~mask;
        }

        pub fn tryWait(self: *Self, mask: u32, mode: EventWaitMode, auto_clear: bool) RtosError!u32 {
            if (mask == 0) return RtosError.InvalidArg;
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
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
            const irq = cfg_mod.enterCritical();
            if (matches(self.flags, mask, mode)) {
                const matched = self.flags & mask;
                if (auto_clear) {
                    self.flags &= ~matched;
                }
                cfg_mod.exitCritical(irq);
                return matched;
            }
            if (timeout_ticks == cfg_mod.no_wait) {
                cfg_mod.exitCritical(irq);
                return RtosError.WouldBlock;
            }

            const tid = self.kernel.currentThread() orelse {
                cfg_mod.exitCritical(irq);
                return RtosError.NotStarted;
            };
            const tcb = &self.kernel.tcbs[tid];
            tcb.wait_event_mask = mask;
            tcb.wait_event_all = (mode == .all);
            tcb.wait_event_clear = auto_clear;
            tcb.wait_event_matched = 0;

            if (self.kernel.pend_switch_hook != null and irq != 0 and timeout_ticks != cfg_mod.no_wait) {
                cfg_mod.exitCritical(irq);
                return RtosError.InvalidState;
            }
            self.kernel.blockCurrentOn(.blocked_event_flags, &self.wait_head, timeout_ticks) catch |err| {
                cfg_mod.exitCritical(irq);
                return err;
            };
            cfg_mod.exitCritical(irq);

            if (self.kernel.pend_switch_hook != null) {
                const wr = tcb.wait_result;
                if (wr == .timed_out) return RtosError.TimedOut;
                if (wr == .aborted) return RtosError.WaitAborted;
                if (wr == .none) return RtosError.InvalidState;
                return tcb.wait_event_matched;
            }
            return 0;
        }

        pub fn set(self: *Self, mask: u32) u32 {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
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
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (self.count_val == 0) return null;
            return self.buf[self.head];
        }

        pub fn deinit(self: *Self) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (self.send_wait_head != invalid_tid or self.recv_wait_head != invalid_tid) {
                return RtosError.WouldBlock;
            }
            self.head = 0;
            self.tail = 0;
            self.count_val = 0;
        }

        pub fn trySend(self: *Self, item: T) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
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
            var deadline: ?u64 = null;
            while (true) {
                const irq = cfg_mod.enterCritical();
                if (self.count_val < capacity) {
                    self.pushRing(item);
                    if (self.recv_wait_head != invalid_tid) {
                        _ = self.kernel.wakeOneFrom(&self.recv_wait_head, .ok);
                    }
                    cfg_mod.exitCritical(irq);
                    return;
                }
                if (timeout_ticks == cfg_mod.no_wait) {
                    cfg_mod.exitCritical(irq);
                    return RtosError.QueueFull;
                }
                if (self.kernel.pend_switch_hook != null and irq != 0) {
                    cfg_mod.exitCritical(irq);
                    return RtosError.InvalidState;
                }
                const tid = self.kernel.currentThread() orelse {
                    cfg_mod.exitCritical(irq);
                    return RtosError.NotStarted;
                };
                const wait_rem: u32 = if (timeout_ticks == cfg_mod.wait_forever)
                    cfg_mod.wait_forever
                else blk: {
                    const dl = deadline orelse dblk: {
                        const d = self.kernel.ticks + @as(u64, timeout_ticks);
                        deadline = d;
                        break :dblk d;
                    };
                    if (self.kernel.ticks >= dl) {
                        cfg_mod.exitCritical(irq);
                        return RtosError.TimedOut;
                    }
                    break :blk @intCast(dl - self.kernel.ticks);
                };
                self.kernel.blockCurrentOn(.blocked_queue_send, &self.send_wait_head, wait_rem) catch |err| {
                    cfg_mod.exitCritical(irq);
                    return err;
                };
                cfg_mod.exitCritical(irq);
                if (self.kernel.pend_switch_hook == null) return;
                const wr = self.kernel.tcbs[tid].wait_result;
                if (wr == .timed_out) return RtosError.TimedOut;
                if (wr == .aborted) return RtosError.WaitAborted;
                if (wr == .none) return RtosError.InvalidState;
            }
        }

        pub fn tryRecv(self: *Self) RtosError!T {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (self.count_val == 0) return RtosError.QueueEmpty;
            const item = self.popRing();
            if (self.send_wait_head != invalid_tid) {
                _ = self.kernel.wakeOneFrom(&self.send_wait_head, .ok);
            }
            return item;
        }

        pub fn recv(self: *Self, timeout_ticks: u32) RtosError!?T {
            var deadline: ?u64 = null;
            while (true) {
                const irq = cfg_mod.enterCritical();
                if (self.count_val > 0) {
                    const item = self.popRing();
                    if (self.send_wait_head != invalid_tid) {
                        _ = self.kernel.wakeOneFrom(&self.send_wait_head, .ok);
                    }
                    cfg_mod.exitCritical(irq);
                    return item;
                }
                if (timeout_ticks == cfg_mod.no_wait) {
                    cfg_mod.exitCritical(irq);
                    return RtosError.QueueEmpty;
                }
                if (self.kernel.pend_switch_hook != null and irq != 0) {
                    cfg_mod.exitCritical(irq);
                    return RtosError.InvalidState;
                }
                const tid = self.kernel.currentThread() orelse {
                    cfg_mod.exitCritical(irq);
                    return RtosError.NotStarted;
                };
                const wait_rem: u32 = if (timeout_ticks == cfg_mod.wait_forever)
                    cfg_mod.wait_forever
                else blk: {
                    const dl = deadline orelse dblk: {
                        const d = self.kernel.ticks + @as(u64, timeout_ticks);
                        deadline = d;
                        break :dblk d;
                    };
                    if (self.kernel.ticks >= dl) {
                        cfg_mod.exitCritical(irq);
                        return RtosError.TimedOut;
                    }
                    break :blk @intCast(dl - self.kernel.ticks);
                };
                self.kernel.blockCurrentOn(.blocked_queue_recv, &self.recv_wait_head, wait_rem) catch |err| {
                    cfg_mod.exitCritical(irq);
                    return err;
                };
                cfg_mod.exitCritical(irq);
                if (self.kernel.pend_switch_hook == null) return null;
                const wr = self.kernel.tcbs[tid].wait_result;
                if (wr == .timed_out) return RtosError.TimedOut;
                if (wr == .aborted) return RtosError.WaitAborted;
                if (wr == .none) return RtosError.InvalidState;
            }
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

test "classic priority inversion prevented by mutex priority inheritance" {
    var k = TestKernel.init();
    var m = try TestMutex.init(&k, false);

    const low = try k.createThread(.{ .name = "low", .priority = 24 });
    const med = try k.createThread(.{ .name = "med", .priority = 16, .auto_start = false });
    const high = try k.createThread(.{ .name = "high", .priority = 8, .auto_start = false });

    try std.testing.expectEqual(low, try k.start());
    // Low acquires mutex.
    try m.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), m.owner());

    // Medium and High become ready -> High preempts Low.
    try k.resumeThread(med);
    try k.resumeThread(high);
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());

    // High tries to acquire mutex held by Low -> High blocks, Low inherits prio 8
    // and runs BEFORE Medium (prio 16)!
    try m.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 8), (try k.tcbConst(low)).effective_priority);

    // Low unlocks mutex -> Low restores prio 24, High acquires mutex & runs immediately.
    try m.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), m.owner());
    try std.testing.expectEqual(@as(rtos.Priority, 24), (try k.tcbConst(low)).effective_priority);

    // High unlocks and sleeps -> Medium runs before Low.
    try m.unlock();
    try k.sleep(10);
    try std.testing.expectEqual(@as(?rtos.ThreadId, med), k.currentThread());
}

test "transitive 3-thread priority inheritance chain propagates and unwinds cleanly" {
    var k = TestKernel.init();
    var m1 = try TestMutex.init(&k, false);
    var m2 = try TestMutex.init(&k, false);

    const low = try k.createThread(.{ .name = "low", .priority = 24 });
    const mid = try k.createThread(.{ .name = "mid", .priority = 16, .auto_start = false });
    const high = try k.createThread(.{ .name = "high", .priority = 4, .auto_start = false });

    // Low acquires m1.
    try std.testing.expectEqual(low, try k.start());
    try m1.lock(rtos.config.wait_forever);

    // Mid preempts Low, acquires m2, then blocks on m1 -> Low boosted to 16.
    try k.resumeThread(mid);
    try std.testing.expectEqual(@as(?rtos.ThreadId, mid), k.currentThread());
    try m2.lock(rtos.config.wait_forever);
    try m1.lock(rtos.config.wait_forever);

    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 16), (try k.tcbConst(low)).effective_priority);

    // High preempts Low and blocks on m2 (owned by Mid, which is blocked on m1 owned by Low).
    // Both Mid AND Low must inherit priority 4 transitively!
    try k.resumeThread(high);
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());
    try m2.lock(rtos.config.wait_forever);

    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 4), (try k.tcbConst(mid)).effective_priority);
    try std.testing.expectEqual(@as(rtos.Priority, 4), (try k.tcbConst(low)).effective_priority);

    // Low unlocks m1 -> Low drops to 24, Mid wakes with prio 4 (still holding m2 for High).
    try m1.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, mid), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 24), (try k.tcbConst(low)).effective_priority);
    try std.testing.expectEqual(@as(rtos.Priority, 4), (try k.tcbConst(mid)).effective_priority);

    // Mid unlocks m2 -> Mid drops to 16, High wakes and takes m2!
    try m2.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 16), (try k.tcbConst(mid)).effective_priority);
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), m2.owner());
}

test "multi-mutex release retains highest remaining inherited priority" {
    var k = TestKernel.init();
    var m1 = try TestMutex.init(&k, false);
    var m2 = try TestMutex.init(&k, false);

    const low = try k.createThread(.{ .name = "low", .priority = 24 });
    const mid = try k.createThread(.{ .name = "mid", .priority = 12, .auto_start = false });
    const high = try k.createThread(.{ .name = "high", .priority = 6, .auto_start = false });

    try std.testing.expectEqual(low, try k.start());
    try m1.lock(rtos.config.wait_forever);
    try m2.lock(rtos.config.wait_forever);

    // Mid blocks on m2 -> Low boosted to 12.
    try k.resumeThread(mid);
    try m2.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(rtos.Priority, 12), (try k.tcbConst(low)).effective_priority);

    // High blocks on m1 -> Low boosted to 6.
    try k.resumeThread(high);
    try m1.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(rtos.Priority, 6), (try k.tcbConst(low)).effective_priority);

    // Low unlocks m1 -> High runs, Low must stay at 12 (not 24!) because Mid still waits on m2.
    try m1.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 12), (try k.tcbConst(low)).effective_priority);

    // High finishes and sleeps -> Low runs (at 12), unlocks m2 -> Mid wakes, Low drops to 24.
    try m1.unlock();
    try k.sleep(5);
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());
    try m2.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, mid), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 24), (try k.tcbConst(low)).effective_priority);
}

test "mutex wait timeout rolls back donated priority inheritance" {
    var k = TestKernel.init();
    var m = try TestMutex.init(&k, false);

    const low = try k.createThread(.{ .name = "low", .priority = 24 });
    const high = try k.createThread(.{ .name = "high", .priority = 6, .auto_start = false });

    try std.testing.expectEqual(low, try k.start());
    try m.lock(rtos.config.wait_forever);

    try k.resumeThread(high);
    try m.lock(4); // High blocks with 4-tick timeout -> Low inherits 6.
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 6), (try k.tcbConst(low)).effective_priority);

    // Advance 4 ticks -> High times out, Low loses inheritance and is preempted by High.
    for (0..4) |_| k.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());
    try std.testing.expectEqual(rtos.config.WaitResult.timed_out, (try k.tcbConst(high)).wait_result);
    try std.testing.expectEqual(@as(rtos.Priority, 24), (try k.tcbConst(low)).effective_priority);
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), m.owner());
}

test "recursive mutex, deadlock guard, and semaphore priority wakeups" {
    var k = TestKernel.init();
    var non_rec = try TestMutex.init(&k, false);
    var rec = try TestMutex.init(&k, true);
    var sem = try TestSem.init(&k, 0, 2);

    const t_low = try k.createThread(.{ .name = "low", .priority = 20 });
    const t_high = try k.createThread(.{ .name = "high", .priority = 8 });
    const t_sig = try k.createThread(.{ .name = "sig", .priority = 25 });

    try std.testing.expectEqual(t_high, try k.start());

    // Non-recursive double lock returns Deadlock.
    try non_rec.tryLock();
    try std.testing.expectError(rtos.RtosError.Deadlock, non_rec.tryLock());
    try non_rec.unlock();

    // Recursive lock counts up/down cleanly.
    try rec.tryLock();
    try rec.tryLock();
    try std.testing.expectEqual(@as(u32, 2), rec.lockCount());
    try rec.unlock();
    try std.testing.expectEqual(@as(u32, 1), rec.lockCount());
    try rec.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, null), rec.owner());

    // Both t_high and t_low block on semaphore; t_sig releases from ISR -> t_high wakes first.
    try sem.acquire(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, t_low), k.currentThread());
    try sem.acquire(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, t_sig), k.currentThread());

    try sem.releaseFromIsr();
    try std.testing.expectEqual(@as(?rtos.ThreadId, t_high), k.currentThread());
    try sem.release();
    try k.sleep(5);
    try std.testing.expectEqual(@as(?rtos.ThreadId, t_low), k.currentThread());
}

test "EventFlags ANY/ALL modes with auto-clear and BoundedQueue blocking" {
    var k = TestKernel.init();
    var ev = TestEvents.init(&k, 0);
    var q = TestQueue.init(&k);

    const w_all = try k.createThread(.{ .name = "w_all", .priority = 8 });
    const w_any = try k.createThread(.{ .name = "w_any", .priority = 12 });
    const prod = try k.createThread(.{ .name = "prod", .priority = 20 });

    try std.testing.expectEqual(w_all, try k.start());

    // w_all waits for bits 0x03 (ALL, auto-clear).
    _ = try ev.wait(0x03, .all, true, rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, w_any), k.currentThread());

    // w_any waits for bits 0x05 (ANY, no auto-clear).
    _ = try ev.wait(0x05, .any, false, rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, prod), k.currentThread());

    // Setting bit 0x01 wakes w_any (0x01 & 0x05 != 0), NOT w_all (missing 0x02).
    try std.testing.expectEqual(@as(u32, 1), ev.set(0x01));
    try std.testing.expectEqual(@as(?rtos.ThreadId, w_any), k.currentThread());
    try std.testing.expectEqual(@as(u32, 0x01), (try k.tcbConst(w_any)).wait_event_matched);

    // w_any blocks on empty queue -> prod runs.
    try std.testing.expectEqual(@as(?u32, null), try q.recv(rtos.config.wait_forever));
    try std.testing.expectEqual(@as(?rtos.ThreadId, prod), k.currentThread());

    // Setting bit 0x02 completes 0x03 -> w_all wakes and auto-clears 0x03.
    try std.testing.expectEqual(@as(u32, 1), ev.set(0x02));
    try std.testing.expectEqual(@as(?rtos.ThreadId, w_all), k.currentThread());
    try std.testing.expectEqual(@as(u32, 0x00), ev.get());

    // w_all sends 4 items into capacity-4 queue; 5th trySend fails QueueFull.
    try q.trySend(10);
    try q.trySend(20);
    try q.trySend(30);
    try q.trySend(40);
    try std.testing.expect(q.isFull());
    try std.testing.expectError(rtos.RtosError.QueueFull, q.trySend(50));

    // w_all blocks trying to send 5th item -> w_any (already woken by first trySend) runs & pops 10.
    try q.send(50, rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, w_any), k.currentThread());
    try std.testing.expectEqual(@as(u32, 10), try q.tryRecv());
    // Popping 10 woke higher-priority w_all!
    try std.testing.expectEqual(@as(?rtos.ThreadId, w_all), k.currentThread());
    try q.trySend(50);
    try std.testing.expectEqual(@as(u32, 20), try q.tryRecv());
    try std.testing.expectEqual(@as(u32, 30), try q.tryRecv());
    try std.testing.expectEqual(@as(u32, 40), try q.tryRecv());
    try std.testing.expectEqual(@as(u32, 50), try q.tryRecv());
    try std.testing.expect(q.isEmpty());
}

test "terminating mutex owner hands ownership to waiting thread and timeouts unlink cleanly" {
    var k = TestKernel.init();
    var m = try TestMutex.init(&k, false);
    var sem = try TestSem.init(&k, 0, 1);
    var ev = TestEvents.init(&k, 0);
    var q = TestQueue.init(&k);

    const owner = try k.createThread(.{ .name = "owner", .priority = 20 });
    const waiter = try k.createThread(.{ .name = "waiter", .priority = 10, .auto_start = false });

    try std.testing.expectEqual(owner, try k.start());
    try m.lock(rtos.config.wait_forever);

    try k.resumeThread(waiter);
    try m.lock(rtos.config.wait_forever); // waiter blocks; owner boosted to 10 & runs.
    try std.testing.expectEqual(@as(?rtos.ThreadId, owner), k.currentThread());

    // Terminating owner must release m directly to waiter!
    try k.terminateThread(owner);
    try std.testing.expectEqual(@as(?rtos.ThreadId, waiter), k.currentThread());
    try std.testing.expectEqual(@as(?rtos.ThreadId, waiter), m.owner());
    try m.unlock();

    // Semaphore, EventFlags, and BoundedQueue timeout cleanup checks.
    try sem.acquire(3);
    for (0..3) |_| k.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, waiter), k.currentThread());
    try std.testing.expectEqual(rtos.config.WaitResult.timed_out, (try k.tcbConst(waiter)).wait_result);
    try std.testing.expectEqual(rtos.config.invalid_tid, sem.wait_head);

    _ = try ev.wait(0x80, .all, true, 2);
    for (0..2) |_| k.tick();
    try std.testing.expectEqual(rtos.config.WaitResult.timed_out, (try k.tcbConst(waiter)).wait_result);
    try std.testing.expectEqual(rtos.config.invalid_tid, ev.wait_head);

    _ = try q.recv(2);
    for (0..2) |_| k.tick();
    try std.testing.expectEqual(rtos.config.WaitResult.timed_out, (try k.tcbConst(waiter)).wait_result);
    try std.testing.expectEqual(rtos.config.invalid_tid, q.recv_wait_head);
}

test "terminating or aborting mutex waiter demotes owner and immediately preempts for medium thread" {
    var k = TestKernel.init();
    var m = try TestMutex.init(&k, false);

    const low = try k.createThread(.{ .name = "low", .priority = 24 });
    const med = try k.createThread(.{ .name = "med", .priority = 16, .auto_start = false });
    const high = try k.createThread(.{ .name = "high", .priority = 6, .auto_start = false });

    try std.testing.expectEqual(low, try k.start());
    try m.lock(rtos.config.wait_forever);

    try k.resumeThread(med);
    try k.resumeThread(high);
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());

    // High blocks on m -> Low inherits prio 6 and runs ahead of Med (prio 16).
    try m.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 6), (try k.tcbConst(low)).effective_priority);

    // Terminating High must demote Low back to 24 AND immediately switch to ready Med (prio 16).
    try k.terminateThread(high);
    try std.testing.expectEqual(@as(rtos.Priority, 24), (try k.tcbConst(low)).effective_priority);
    try std.testing.expectEqual(@as(?rtos.ThreadId, med), k.currentThread());

    // Verify abortWait on a mutex-blocked waiter also rolls back donated priority.
    const high2 = try k.createThread(.{ .name = "high2", .priority = 6 });
    try std.testing.expectEqual(@as(?rtos.ThreadId, high2), k.currentThread());
    try m.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 6), (try k.tcbConst(low)).effective_priority);

    try k.abortWait(high2);
    try std.testing.expectEqual(@as(?rtos.ThreadId, high2), k.currentThread());
    try std.testing.expectEqual(rtos.config.WaitResult.aborted, (try k.tcbConst(high2)).wait_result);
    try std.testing.expectEqual(@as(rtos.Priority, 24), (try k.tcbConst(low)).effective_priority);
}

test "deep 6-level transitive priority inheritance chain boosts and unwinds on timeout" {
    var k = K.init();
    var ms: [5]M = undefined;
    for (&ms) |*m| m.* = try M.init(&k, false);

    // T0 (lowest prio 28) -> T1 (24) -> T2 (20) -> T3 (16) -> T4 (12) -> T5 (highest prio 2).
    const prios = [_]rtos.Priority{ 28, 24, 20, 16, 12, 2 };
    var tids: [6]rtos.ThreadId = undefined;
    for (prios, 0..) |p, idx| {
        tids[idx] = try k.createThread(.{
            .name = "chain",
            .priority = p,
            .auto_start = (idx == 0),
        });
    }

    try std.testing.expectEqual(tids[0], try k.start());
    try ms[0].lock(rtos.config.wait_forever);

    for (1..5) |i| {
        try k.resumeThread(tids[i]);
        try std.testing.expectEqual(@as(?rtos.ThreadId, tids[i]), k.currentThread());
        try ms[i].lock(rtos.config.wait_forever);
        try ms[i - 1].lock(rtos.config.wait_forever);
        for (0..i) |j| {
            try std.testing.expectEqual(prios[i], (try k.tcbConst(tids[j])).effective_priority);
        }
        try std.testing.expectEqual(@as(?rtos.ThreadId, tids[0]), k.currentThread());
        try assertKernelPiInvariants(&k);
    }

    // T5 (prio 2) blocks on m4 with a 5-tick timeout -> entire chain boosted to prio 2!
    try k.resumeThread(tids[5]);
    try std.testing.expectEqual(@as(?rtos.ThreadId, tids[5]), k.currentThread());
    try ms[4].lock(5);
    for (0..5) |j| {
        try std.testing.expectEqual(@as(rtos.Priority, 2), (try k.tcbConst(tids[j])).effective_priority);
    }
    try assertKernelPiInvariants(&k);

    // Advance 5 ticks -> T5 times out on m4; priority must transitively unwind to 12 across T0..T4!
    for (0..5) |_| k.tick();
    try std.testing.expectEqual(rtos.config.WaitResult.timed_out, (try k.tcbConst(tids[5])).wait_result);
    for (0..5) |j| {
        try std.testing.expectEqual(@as(rtos.Priority, 12), (try k.tcbConst(tids[j])).effective_priority);
    }
    try assertKernelPiInvariants(&k);

    try k.suspendThread(tids[5]);
    for (0..5) |i| {
        try std.testing.expectEqual(@as(?rtos.ThreadId, tids[i]), k.currentThread());
        try ms[i].unlock();
        try std.testing.expectEqual(prios[i], (try k.tcbConst(tids[i])).effective_priority);
        try assertKernelPiInvariants(&k);
    }
}

test "terminating high-priority waiter transitively unwinds inherited priority" {
    var k = K.init();
    var m1 = try M.init(&k, false);
    var m2 = try M.init(&k, false);

    const low = try k.createThread(.{ .name = "low", .priority = 26 });
    const mid = try k.createThread(.{ .name = "mid", .priority = 18, .auto_start = false });
    const high = try k.createThread(.{ .name = "high", .priority = 3, .auto_start = false });

    try std.testing.expectEqual(low, try k.start());
    try m1.lock(rtos.config.wait_forever);

    try k.resumeThread(mid);
    try m2.lock(rtos.config.wait_forever);
    try m1.lock(rtos.config.wait_forever);

    try k.resumeThread(high);
    try m2.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(rtos.Priority, 3), (try k.tcbConst(low)).effective_priority);
    try std.testing.expectEqual(@as(rtos.Priority, 3), (try k.tcbConst(mid)).effective_priority);

    try k.terminateThread(high);
    try std.testing.expectEqual(@as(rtos.Priority, 18), (try k.tcbConst(mid)).effective_priority);
    try std.testing.expectEqual(@as(rtos.Priority, 18), (try k.tcbConst(low)).effective_priority);
    try assertKernelPiInvariants(&k);

    try k.terminateThread(mid);
    try std.testing.expectEqual(@as(rtos.Priority, 26), (try k.tcbConst(low)).effective_priority);
    try assertKernelPiInvariants(&k);
    try m1.unlock();
}

test "multi-thread deadlock cycles (2-node AB-BA and 3-node ring) rejected cleanly" {
    var k = K.init();
    var m1 = try M.init(&k, false);
    var m2 = try M.init(&k, false);
    var m3 = try M.init(&k, false);

    const t1 = try k.createThread(.{ .name = "t1", .priority = 20 });
    const t2 = try k.createThread(.{ .name = "t2", .priority = 15, .auto_start = false });
    const t3 = try k.createThread(.{ .name = "t3", .priority = 10, .auto_start = false });

    try std.testing.expectEqual(t1, try k.start());
    try m1.lock(rtos.config.wait_forever);

    try std.testing.expectError(rtos.RtosError.Deadlock, m1.lock(rtos.config.wait_forever));

    try k.resumeThread(t2);
    try m2.lock(rtos.config.wait_forever);
    try m1.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, t1), k.currentThread());

    try std.testing.expectError(rtos.RtosError.Deadlock, m2.lock(rtos.config.wait_forever));
    try assertKernelPiInvariants(&k);

    try k.resumeThread(t3);
    try m3.lock(rtos.config.wait_forever);
    try m2.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, t1), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 10), (try k.tcbConst(t1)).effective_priority);

    try std.testing.expectError(rtos.RtosError.Deadlock, m3.lock(rtos.config.wait_forever));
    try assertKernelPiInvariants(&k);

    try m1.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, t2), k.currentThread());
    try m1.unlock();
    try m2.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, t3), k.currentThread());
    try m3.unlock();
    try m2.unlock();
    try assertKernelPiInvariants(&k);
}

test "recursive mutex priority inheritance and dynamic setPriority propagation" {
    var k = K.init();
    var rec = try M.init(&k, true);

    const low = try k.createThread(.{ .name = "low", .priority = 24 });
    const high = try k.createThread(.{ .name = "high", .priority = 6, .auto_start = false });

    try std.testing.expectEqual(low, try k.start());
    for (0..5) |_| try rec.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(u32, 5), rec.lockCount());

    try k.resumeThread(high);
    try rec.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(rtos.Priority, 6), (try k.tcbConst(low)).effective_priority);

    try k.setPriority(high, 2);
    try std.testing.expectEqual(@as(rtos.Priority, 2), (try k.tcbConst(low)).effective_priority);

    try k.setPriority(high, 10);
    try std.testing.expectEqual(@as(rtos.Priority, 10), (try k.tcbConst(low)).effective_priority);
    try assertKernelPiInvariants(&k);

    for (0..4) |_| {
        try rec.unlock();
        try std.testing.expectEqual(@as(?rtos.ThreadId, low), rec.owner());
        try std.testing.expectEqual(@as(rtos.Priority, 10), (try k.tcbConst(low)).effective_priority);
    }
    try rec.unlock();
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());
    try std.testing.expectEqual(@as(rtos.Priority, 24), (try k.tcbConst(low)).effective_priority);
    try rec.unlock();
    try assertKernelPiInvariants(&k);
}

test "starvation-freedom under equal-priority round-robin with periodic high-prio bursts" {
    var k = K.init();
    var shared = try M.init(&k, false);

    var workers: [4]rtos.ThreadId = undefined;
    for (&workers) |*w| {
        w.* = try k.createThread(.{
            .name = "rr_worker",
            .priority = 12,
            .time_slice_ticks = 2,
        });
    }
    const burst = try k.createThread(.{
        .name = "burst",
        .priority = 4,
        .auto_start = false,
    });

    _ = try k.start();
    var work_done = [_]u32{ 0, 0, 0, 0 };
    var burst_runs: u32 = 0;

    for (0..2000) |step| {
        if (step % 25 == 0 and (try k.tcbConst(burst)).state == .suspended) {
            try k.resumeThread(burst);
        }
        const cur = k.currentThread().?;
        if (cur == burst) {
            if (shared.tryLock()) |_| {
                try shared.unlock();
            } else |_| {}
            burst_runs += 1;
            try k.suspendThread(burst);
        } else {
            for (workers, 0..) |w, idx| {
                if (cur == w) {
                    if (shared.owner() == w) {
                        try shared.unlock();
                        work_done[idx] += 1;
                    } else if (shared.tryLock()) |_| {} else |_| {}
                    break;
                }
            }
        }
        k.tick();
    }

    try std.testing.expect(burst_runs >= 75);
    var min_done: u32 = std.math.maxInt(u32);
    var max_done: u32 = 0;
    for (work_done) |d| {
        try std.testing.expect(d >= 50);
        if (d < min_done) min_done = d;
        if (d > max_done) max_done = d;
    }
    try std.testing.expect(max_done <= min_done * 2);
}

test "deterministic 10,000-op PRNG mutex PI and deadlock invariant soak" {
    var prng = std.Random.DefaultPrng.init(0xA8F1_7510_DEAD_BEEF);
    const rng = prng.random();

    var k = K.init();
    var ms: [6]M = undefined;
    for (&ms, 0..) |*m, i| {
        m.* = try M.init(&k, (i % 3) == 0);
    }

    var tids: [12]rtos.ThreadId = undefined;
    for (&tids, 0..) |*tid, i| {
        tid.* = try k.createThread(.{
            .name = "fuzz",
            .priority = @intCast(4 + (i * 2)),
            .time_slice_ticks = 3,
        });
    }
    _ = try k.start();

    var deadlocks_caught: u32 = 0;
    var locks_succeeded: u32 = 0;
    var unlocks_succeeded: u32 = 0;

    for (0..10_000) |step| {
        const cur = k.currentThread().?;
        const action = rng.intRangeLessThan(u8, 0, 10);

        if (cur == k.idle_tid) {
            k.tick();
        } else if (action < 4) {
            const mid = rng.intRangeLessThan(usize, 0, ms.len);
            const timeout: u32 = if (rng.boolean()) rtos.config.no_wait else rng.intRangeAtMost(u32, 1, 8);
            if (ms[mid].lock(timeout)) |_| {
                locks_succeeded += 1;
            } else |err| switch (err) {
                rtos.RtosError.Deadlock => deadlocks_caught += 1,
                rtos.RtosError.WouldBlock, rtos.RtosError.OutOfSlots => {},
                else => return err,
            }
        } else if (action < 7) {
            const tcb = try k.tcbConst(cur);
            if (tcb.held_mutex_count > 0) {
                const pick = rng.intRangeLessThan(usize, 0, tcb.held_mutex_count);
                const mid = tcb.held_mutexes[pick];
                try ms[mid].unlock();
                unlocks_succeeded += 1;
            } else {
                try k.yield();
            }
        } else if (action == 7) {
            const target = tids[rng.intRangeLessThan(usize, 0, tids.len)];
            const new_p: rtos.Priority = @intCast(rng.intRangeAtMost(u8, 2, 28));
            k.setPriority(target, new_p) catch {};
        } else if (action == 8) {
            try k.yield();
        } else {
            k.tick();
        }

        if ((step % 25) == 0 or step == 9_999) {
            try assertKernelPiInvariants(&k);
        }
    }

    try std.testing.expect(locks_succeeded > 500);
    try std.testing.expect(unlocks_succeeded > 400);
    try std.testing.expect(deadlocks_caught > 0);
}

const std = @import("std");
const rtos = @import("root.zig");

const test_cfg = rtos.KernelConfig{
    .max_threads = 16,
    .max_timers = 8,
    .timer_wheel_slots = 16,
    .max_mutexes = 8,
    .max_held_mutexes_per_thread = 4,
};

const TestKernel = rtos.Kernel(test_cfg);
const TestMutex = rtos.Mutex(test_cfg);
const TestSem = rtos.Semaphore(test_cfg);
const TestEvents = rtos.EventFlags(test_cfg);
const TestQueue = rtos.BoundedQueue(test_cfg, u32, 4);

const stress_cfg = rtos.KernelConfig{
    .max_threads = 20,
    .max_timers = 8,
    .timer_wheel_slots = 32,
    .max_mutexes = 10,
    .max_held_mutexes_per_thread = 6,
};

const K = rtos.Kernel(stress_cfg);
const M = rtos.Mutex(stress_cfg);

fn assertKernelPiInvariants(k: *const K) !void {
    for (0..stress_cfg.max_threads) |i| {
        const tid: rtos.ThreadId = @intCast(i);
        const tcb = &k.tcbs[tid];
        if (tcb.state == .unused or tcb.state == .terminated) continue;
        if (tid == k.idle_tid) continue;

        var expected: rtos.Priority = tcb.base_priority;
        for (tcb.held_mutexes[0..tcb.held_mutex_count]) |mid| {
            try std.testing.expectEqual(tid, k.mutexes[mid].owner);
            const head = k.mutexes[mid].wait_head;
            if (head != rtos.config.invalid_tid) {
                const wp = k.tcbs[head].effective_priority;
                if (wp < expected) expected = wp;
            }
        }
        try std.testing.expectEqual(expected, tcb.effective_priority);

        // Verify wait graph has no cycles (deadlock freedom).
        if (tcb.state == .blocked_mutex) {
            var cur_mid = tcb.blocked_on_mutex;
            var hops: usize = 0;
            while (cur_mid != rtos.config.invalid_mutex_id) : (hops += 1) {
                try std.testing.expect(hops < stress_cfg.max_threads);
                const own = k.mutexes[cur_mid].owner;
                try std.testing.expect(own != rtos.config.invalid_tid);
                try std.testing.expect(own != tid);
                if (k.tcbs[own].state != .blocked_mutex) break;
                cur_mid = k.tcbs[own].blocked_on_mutex;
            }
        }
    }
}
