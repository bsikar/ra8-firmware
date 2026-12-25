//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core priority-preemptive static TCB scheduler (`RA8FW-1619`).
//!
//! - O(1) highest-priority selection via single-word `@clz` ready bitmap.
//! - Per-priority intrusive doubly-linked FIFO queues (zero heap allocation).
//! - Both FIFO (time_slice == 0) and round-robin time-slicing (time_slice > 0).
//! - Hashed sleep/timeout wheel + software `TimerWheel` driven by SysTick.
//! - Transitive priority-inheritance engine backing `Mutex`.

const std = @import("std");
const cfg_mod = @import("config.zig");
const tcb_mod = @import("tcb.zig");
const timer_mod = @import("timer.zig");

const KernelConfig = cfg_mod.KernelConfig;
const ThreadId = cfg_mod.ThreadId;
const MutexId = cfg_mod.MutexId;
const Priority = cfg_mod.Priority;
const RtosError = cfg_mod.RtosError;
const WaitResult = cfg_mod.WaitResult;
const ThreadState = tcb_mod.ThreadState;
const ThreadDesc = tcb_mod.ThreadDesc;
const ArchContext = tcb_mod.ArchContext;
const invalid_tid = cfg_mod.invalid_tid;
const invalid_mutex_id = cfg_mod.invalid_mutex_id;
/// Internal mutex state managed inside the kernel so transitive priority
/// inheritance and timeout priority restoration operate without dynamic
/// memory or cyclic module imports.
pub const MutexSlot = struct {
    allocated: bool = false,
    recursive: bool = false,
    owner: ThreadId = invalid_tid,
    lock_count: u32 = 0,
    wait_head: ThreadId = invalid_tid,
};

/// Optional platform hook invoked whenever the scheduler requests a context
/// switch (on ARMv8-M this pends `PendSV`; on host tests it is null so the
/// kernel dispatches deterministically inline).
pub const PendSwitchHook = *const fn () void;

/// Optional exit trampoline address stored in initial thread `LR`.
fn defaultExitTrampoline() void {}

pub fn Kernel(comptime cfg: KernelConfig) type {
    comptime cfg.validate();

    const TcbType = tcb_mod.Tcb(cfg);
    const TimerWheelType = timer_mod.TimerWheel(cfg);
    const sleep_mask: usize = cfg.timer_wheel_slots - 1;

    return struct {
        const Self = @This();
        pub const config = cfg;
        pub const Tcb = TcbType;

        started: bool = false,
        current_tid: ThreadId = invalid_tid,
        idle_tid: ThreadId = invalid_tid,

        ready_bitmap: u32 = 0,
        ready_head: [cfg_mod.priority_levels]ThreadId =
            @splat(invalid_tid),
        ready_tail: [cfg_mod.priority_levels]ThreadId =
            @splat(invalid_tid),

        sleep_buckets: [cfg.timer_wheel_slots]ThreadId =
            @splat(invalid_tid),

        tcbs: [cfg.max_threads]TcbType = @splat(.{}),
        mutexes: [cfg.max_mutexes]MutexSlot = @splat(.{}),
        idle_stack: [384]u8 align(8) = undefined,

        timer_wheel: TimerWheelType = TimerWheelType.init(),

        preempt_disable_depth: u32 = 0,
        switch_pending: bool = false,
        rotate_current: bool = false,
        in_isr_depth: u32 = 0,

        ticks: u64 = 0,
        context_switches: u64 = 0,
        idle_ticks: u64 = 0,

        /// Pointer to the wait queue head pointer for each blocked thread so
        /// timeout expiry can unlink a timed-out waiter cleanly.
        wait_queue_ref: [cfg.max_threads]?*ThreadId = @splat(null),

        /// When set (e.g. on ARMv8-M), `dispatchIfAllowed()` calls this hook to
        /// pend `PendSV` instead of calling `commitSwitch()` inline.
        pend_switch_hook: ?PendSwitchHook = null,

        /// Initialize a `Kernel` in place without materializing a large `.rodata` template.
        pub fn initInPlace(self: *Self) void {
            const bytes = std.mem.asBytes(self);
            @memset(bytes, 0);
            self.current_tid = invalid_tid;
            self.idle_tid = 0;
            for (&self.ready_head, &self.ready_tail) |*h, *t| {
                h.* = invalid_tid;
                t.* = invalid_tid;
            }
            for (&self.sleep_buckets) |*b| b.* = invalid_tid;
            for (&self.tcbs, 0..) |*tcb, i| {
                tcb.* = .{ .id = @intCast(i) };
            }
            for (&self.mutexes) |*m| m.* = .{};
            self.timer_wheel = TimerWheelType.init();
            self.initIdleTcb();
            self.enqueueReadyTail(0);
        }

        fn idleThreadEntry(_: usize) void {
            while (true) {
                if (comptime cfg_mod.is_armv8m_target) {
                    asm volatile ("wfi");
                }
            }
        }

        fn initIdleTcb(self: *Self) void {
            const idle = &self.tcbs[0];
            idle.state = .ready;
            idle.base_priority = cfg_mod.prio_idle;
            idle.effective_priority = cfg_mod.prio_idle;
            idle.entry = &idleThreadEntry;
            idle.stack_base = @intFromPtr(&self.idle_stack);
            idle.stack_size = self.idle_stack.len;
            if (tcb_mod.initStackFrame(&self.idle_stack, @intFromPtr(&idleThreadEntry), 0, @intFromPtr(&idleThreadEntry), false)) |st| {
                idle.arch = .{ .sp = st.sp, .stack_limit = st.stack_limit };
            } else |_| {}
            idle.setName("idle");
        }

        /// Initialize a fresh kernel with a built-in idle thread at `prio_idle`.
        pub fn init() Self {
            var self: Self = undefined;
            self.initInPlace();
            return self;
        }

        /// Return the highest ready priority via single-instruction `@clz`.
        pub inline fn highestReadyPriority(self: *const Self) ?Priority {
            if (self.ready_bitmap == 0) return null;
            return @intCast(@clz(self.ready_bitmap));
        }

        /// Create a static thread in the first free TCB slot.
        pub fn createThread(self: *Self, desc: ThreadDesc) RtosError!ThreadId {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            var slot_idx: ?usize = null;
            for (self.tcbs, 0..) |tcb, i| {
                if (tcb.state == .unused or tcb.state == .terminated) {
                    if (i != self.idle_tid) {
                        slot_idx = i;
                        break;
                    }
                }
            }
            const idx = slot_idx orelse return RtosError.OutOfSlots;
            const tid: ThreadId = @intCast(idx);

            var arch_ctx = ArchContext{
                .control_npriv = @backingInt(desc.privilege),
                .mpu_table_ptr = desc.mpu_table_ptr,
                .mpu_region_count = desc.mpu_region_count,
            };
            var stack_base: usize = 0;
            var stack_size: u32 = 0;

            if (desc.stack) |stack| {
                if (stack.len > std.math.maxInt(u32)) return RtosError.InvalidStack;
                const entry_addr: usize = if (desc.entry) |fn_ptr| @intFromPtr(fn_ptr) else desc.entry_addr;
                const exit_addr: usize = @intFromPtr(&defaultExitTrampoline);
                const initialized = try tcb_mod.initStackFrameWithPic(
                    stack,
                    entry_addr,
                    desc.arg,
                    exit_addr,
                    desc.use_fp,
                    desc.pic_base,
                );
                arch_ctx.sp = initialized.sp;
                arch_ctx.stack_limit = initialized.stack_limit;
                stack_base = @intFromPtr(stack.ptr);
                stack_size = @intCast(stack.len);
            }

            const slice = if (desc.time_slice_ticks > 0)
                desc.time_slice_ticks
            else
                cfg.default_time_slice_ticks;

            self.tcbs[idx] = .{
                .arch = arch_ctx,
                .id = tid,
                .state = if (desc.auto_start) .ready else .suspended,
                .base_priority = desc.priority,
                .effective_priority = desc.priority,
                .time_slice_ticks = slice,
                .slice_remaining = slice,
                .stack_base = stack_base,
                .stack_size = stack_size,
                .entry = desc.entry,
                .arg = desc.arg,
                .privilege = desc.privilege,
                .world = desc.world,
                .module_id = desc.module_id,
                .use_fp = desc.use_fp,
            };
            self.tcbs[idx].setName(desc.name);
            self.wait_queue_ref[idx] = null;

            if (desc.auto_start) {
                self.enqueueReadyTail(tid);
                if (self.started) {
                    self.requestSwitchIfHigher(desc.priority);
                }
            }
            return tid;
        }

        /// Start scheduling and dispatch the highest-priority ready thread.
        pub fn start(self: *Self) RtosError!ThreadId {
            if (self.started) return RtosError.AlreadyStarted;
            const idle = &self.tcbs[0];
            if (idle.stack_base != @intFromPtr(&self.idle_stack) or idle.arch.sp == 0) {
                // Rebind idle stack in case Kernel.init() returned Self by value.
                idle.stack_base = @intFromPtr(&self.idle_stack);
                idle.stack_size = self.idle_stack.len;
                if (tcb_mod.initStackFrame(&self.idle_stack, @intFromPtr(&idleThreadEntry), 0, @intFromPtr(&idleThreadEntry), false)) |st| {
                    idle.arch.sp = st.sp;
                    idle.arch.stack_limit = st.stack_limit;
                } else |_| {}
            }
            self.started = true;
            _ = self.commitSwitch();
            return self.current_tid;
        }

        /// Return the currently executing thread ID (or `null` before `start`).
        pub fn currentThread(self: *const Self) ?ThreadId {
            if (self.current_tid == invalid_tid) return null;
            return self.current_tid;
        }

        /// Return a mutable pointer to a thread's TCB.
        pub fn tcbPtr(self: *Self, tid: ThreadId) RtosError!*TcbType {
            if (tid >= cfg.max_threads or self.tcbs[tid].state == .unused) {
                return RtosError.InvalidArg;
            }
            return &self.tcbs[tid];
        }

        /// Return a const pointer to a thread's TCB.
        pub fn tcbConst(self: *const Self, tid: ThreadId) RtosError!*const TcbType {
            if (tid >= cfg.max_threads or self.tcbs[tid].state == .unused) {
                return RtosError.InvalidArg;
            }
            return &self.tcbs[tid];
        }

        /// Enter a preemption-disabled critical section (nestable).
        pub fn lockPreemption(self: *Self) void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            self.preempt_disable_depth += 1;
        }

        /// Leave a preemption-disabled critical section; dispatches deferred switch.
        pub fn unlockPreemption(self: *Self) void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (self.preempt_disable_depth == 0) return;
            self.preempt_disable_depth -= 1;
            if (self.preempt_disable_depth == 0 and self.switch_pending) {
                self.dispatchIfAllowed();
            }
        }

        /// Enter ISR context (defers switches until outermost ISR exits).
        pub fn enterIsr(self: *Self) void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            self.in_isr_depth += 1;
        }

        /// Exit ISR context and dispatch pending switch if leaving outermost ISR.
        pub fn exitIsr(self: *Self) void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (self.in_isr_depth == 0) return;
            self.in_isr_depth -= 1;
            if (self.in_isr_depth == 0 and self.switch_pending) {
                self.dispatchIfAllowed();
            }
        }

        /// Return total SysTick ticks elapsed since kernel init.
        pub fn tickCount(self: *const Self) u64 {
            return self.ticks;
        }

        /// Return elapsed uptime in milliseconds (wrapping 32-bit, matching `fw_os`).
        pub fn uptimeMs(self: *const Self) u32 {
            const ms: u128 = (@as(u128, self.ticks) * 1000) / @as(u128, cfg.tick_hz);
            return @truncate(ms);
        }

        /// Voluntarily yield the CPU to the next ready thread of equal or higher priority.
        pub fn yield(self: *Self) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (!self.started or self.current_tid == invalid_tid) return RtosError.NotStarted;
            self.rotate_current = true;
            self.switch_pending = true;
            self.dispatchIfAllowed();
        }

        /// Put the current thread to sleep for `ticks` ticks.
        /// `sleep(0)` is equivalent to `yield()`.
        pub fn sleep(self: *Self, sleep_ticks: u32) RtosError!void {
            if (sleep_ticks == 0) {
                return self.yield();
            }
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (!self.started or self.current_tid == invalid_tid) return RtosError.NotStarted;
            if (self.current_tid == self.idle_tid) return RtosError.InvalidState;
            const tid = self.current_tid;
            self.tcbs[tid].state = .sleeping;
            self.tcbs[tid].wait_result = .none;
            self.insertSleepWheel(tid, self.ticks + @as(u64, sleep_ticks));
            self.switch_pending = true;
            self.dispatchIfAllowed();
        }

        /// Suspend a ready or running thread until `resumeThread` is called.
        pub fn suspendThread(self: *Self, tid: ThreadId) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (tid >= cfg.max_threads or tid == self.idle_tid) return RtosError.InvalidArg;
            const tcb = &self.tcbs[tid];
            switch (tcb.state) {
                .ready => {
                    self.removeReady(tid);
                    tcb.state = .suspended;
                },
                .running => {
                    tcb.state = .suspended;
                    self.switch_pending = true;
                    self.dispatchIfAllowed();
                },
                .suspended => {},
                else => return RtosError.InvalidState,
            }
        }

        /// Resume a suspended thread.
        pub fn resumeThread(self: *Self, tid: ThreadId) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (tid >= cfg.max_threads or tid == self.idle_tid) return RtosError.InvalidArg;
            const tcb = &self.tcbs[tid];
            if (tcb.state != .suspended) return RtosError.InvalidState;
            tcb.state = .ready;
            self.enqueueReadyTail(tid);
            if (self.started) {
                self.requestSwitchIfHigher(tcb.effective_priority);
            }
        }

        /// Terminate a thread (releases held mutexes and unlinks from queues).
        pub fn terminateThread(self: *Self, tid: ThreadId) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (tid >= cfg.max_threads or tid == self.idle_tid) return RtosError.InvalidArg;
            const tcb = &self.tcbs[tid];
            if (tcb.state == .unused or tcb.state == .terminated) return RtosError.InvalidState;

            const prev_state = tcb.state;
            const blocked_mid = tcb.blocked_on_mutex;
            if (prev_state == .ready) self.removeReady(tid);
            if (tcb.in_sleep_wheel) self.removeSleepWheel(tid);
            self.unlinkFromWaitQueue(tid);
            tcb.blocked_on_mutex = invalid_mutex_id;

            if (prev_state == .blocked_mutex and blocked_mid != invalid_mutex_id) {
                const owner = self.mutexes[blocked_mid].owner;
                if (owner != invalid_tid) self.recalculatePriority(owner);
            }

            tcb.state = .terminated;
            while (tcb.held_mutex_count > 0) {
                const mid = tcb.held_mutexes[tcb.held_mutex_count - 1];
                self.releaseMutexInternal(mid, tid, true) catch break;
            }

            if (prev_state == .running or self.switch_pending) {
                self.switch_pending = true;
                self.dispatchIfAllowed();
            }
        }

        /// Change a thread's base priority (effective priority stays at least as
        /// urgent as any inherited priority from held mutexes).
        pub fn setPriority(self: *Self, tid: ThreadId, new_base: Priority) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (tid >= cfg.max_threads or tid == self.idle_tid) return RtosError.InvalidArg;
            const tcb = &self.tcbs[tid];
            if (tcb.state == .unused or tcb.state == .terminated) return RtosError.InvalidState;
            tcb.base_priority = new_base;
            self.recalculatePriority(tid);
            if (self.started) {
                self.switch_pending = true;
                self.dispatchIfAllowed();
            }
        }

        /// Advance the kernel by one SysTick:
        /// 1. Increments `ticks` and advances the software `timer_wheel`.
        /// 2. Wakes sleeping and timed-out blocked threads in the active bucket.
        /// 3. Decrements the current thread's round-robin time slice if active.
        /// 4. Triggers preemption/rotation if needed.
        pub fn tick(self: *Self) void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            self.enterIsr();
            defer self.exitIsr();

            self.ticks += 1;
            if (self.current_tid == self.idle_tid) {
                self.idle_ticks += 1;
            }

            _ = self.timer_wheel.advanceTick();

            const bidx: usize = @intCast(self.ticks & sleep_mask);
            var cur = self.sleep_buckets[bidx];
            while (cur != invalid_tid) {
                const next = self.tcbs[cur].sleep_next;
                if (self.tcbs[cur].wake_tick <= self.ticks) {
                    self.removeSleepWheel(cur);
                    self.handleThreadTimeout(cur);
                }
                cur = next;
            }

            if (self.started and self.current_tid != invalid_tid and self.current_tid != self.idle_tid) {
                const running = &self.tcbs[self.current_tid];
                if (running.state == .running and running.time_slice_ticks > 0) {
                    if (running.slice_remaining > 0) {
                        running.slice_remaining -= 1;
                    }
                    if (running.slice_remaining == 0) {
                        running.slice_remaining = running.time_slice_ticks;
                        if (self.ready_head[running.effective_priority] != invalid_tid) {
                            self.rotate_current = true;
                            self.switch_pending = true;
                        }
                    }
                }
            }
        }

        /// Select the next thread to run and update `current_tid`.
        /// Returns `true` if a context switch to a different thread occurred.
        pub fn commitSwitch(self: *Self) bool {
            if (!self.started) return false;
            self.switch_pending = false;

            const prev_tid = self.current_tid;
            const prev_running = (prev_tid != invalid_tid and self.tcbs[prev_tid].state == .running);

            const best_opt = self.highestReadyPriority();
            if (prev_running) {
                const prev = &self.tcbs[prev_tid];
                const best = best_opt orelse {
                    self.rotate_current = false;
                    return false;
                };

                const should_preempt = best < prev.effective_priority;
                const should_rotate = self.rotate_current and best <= prev.effective_priority;
                self.rotate_current = false;

                if (!should_preempt and !should_rotate) {
                    return false;
                }

                prev.state = .ready;
                if (should_rotate and !should_preempt) {
                    self.enqueueReadyTail(prev_tid);
                } else {
                    self.enqueueReadyHead(prev_tid);
                }
            } else {
                self.rotate_current = false;
            }

            const chosen_prio = self.highestReadyPriority() orelse {
                self.current_tid = self.idle_tid;
                self.tcbs[self.idle_tid].state = .running;
                return self.current_tid != prev_tid;
            };

            const next_tid = self.dequeueReadyHead(chosen_prio);
            const next = &self.tcbs[next_tid];
            next.state = .running;
            if (next.time_slice_ticks > 0 and next.slice_remaining == 0) {
                next.slice_remaining = next.time_slice_ticks;
            }
            self.current_tid = next_tid;
            next.dispatch_count += 1;

            if (next_tid != prev_tid) {
                self.context_switches += 1;
                return true;
            }
            return false;
        }

        // Internal sync & wait-queue helpers used by `sync.zig`

        pub fn blockCurrentOn(
            self: *Self,
            state: ThreadState,
            wait_head: *ThreadId,
            timeout_ticks: u32,
        ) RtosError!void {
            if (!self.started or self.current_tid == invalid_tid) return RtosError.NotStarted;
            if (self.current_tid == self.idle_tid) return RtosError.InvalidState;
            if (self.in_isr_depth > 0) return RtosError.InvalidState;
            if (timeout_ticks == cfg_mod.no_wait) return RtosError.WouldBlock;

            const tid = self.current_tid;
            const tcb = &self.tcbs[tid];
            tcb.state = state;
            tcb.wait_result = .none;

            self.insertWaitQueuePriority(wait_head, tid);
            self.wait_queue_ref[tid] = wait_head;

            if (timeout_ticks != cfg_mod.wait_forever) {
                self.insertSleepWheel(tid, self.ticks + @as(u64, timeout_ticks));
            }

            self.switch_pending = true;
            self.dispatchIfAllowed();
        }

        pub fn wakeOneFrom(self: *Self, wait_head: *ThreadId, result: WaitResult) ?ThreadId {
            const tid = wait_head.*;
            if (tid == invalid_tid) return null;
            self.unlinkWaitNode(wait_head, tid);
            self.wait_queue_ref[tid] = null;
            if (self.tcbs[tid].in_sleep_wheel) {
                self.removeSleepWheel(tid);
            }
            self.tcbs[tid].wait_result = result;
            self.tcbs[tid].state = .ready;
            self.enqueueReadyTail(tid);
            self.requestSwitchIfHigher(self.tcbs[tid].effective_priority);
            return tid;
        }

        pub fn wakeSpecificFrom(self: *Self, wait_head: *ThreadId, tid: ThreadId, result: WaitResult) void {
            if (tid >= cfg.max_threads) return;
            switch (self.tcbs[tid].state) {
                .blocked_mutex,
                .blocked_semaphore,
                .blocked_event_flags,
                .blocked_queue_send,
                .blocked_queue_recv,
                => {},
                else => return,
            }
            if (self.wait_queue_ref[tid] != wait_head) return;
            self.unlinkWaitNode(wait_head, tid);
            self.wait_queue_ref[tid] = null;
            if (self.tcbs[tid].in_sleep_wheel) {
                self.removeSleepWheel(tid);
            }
            self.tcbs[tid].wait_result = result;
            self.tcbs[tid].state = .ready;
            self.enqueueReadyTail(tid);
            self.requestSwitchIfHigher(self.tcbs[tid].effective_priority);
        }

        /// Abort a sleeping or blocked wait on `tid` and mark it ready.
        pub fn abortWait(self: *Self, tid: ThreadId) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (tid >= cfg.max_threads or tid == self.idle_tid) return RtosError.InvalidArg;
            switch (self.tcbs[tid].state) {
                .sleeping, .blocked_mutex, .blocked_semaphore, .blocked_event_flags, .blocked_queue_send, .blocked_queue_recv => {},
                else => return RtosError.InvalidState,
            }
            if (self.tcbs[tid].in_sleep_wheel) self.removeSleepWheel(tid);
            self.wakeBlockedThread(tid, .aborted);
            if (self.switch_pending) self.dispatchIfAllowed();
        }

        pub fn allocMutex(self: *Self, recursive: bool) RtosError!MutexId {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            for (&self.mutexes, 0..) |*slot, i| {
                if (!slot.allocated) {
                    slot.* = .{ .allocated = true, .recursive = recursive };
                    return @intCast(i);
                }
            }
            return RtosError.OutOfSlots;
        }

        pub fn deinitMutex(self: *Self, mid: MutexId) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (mid >= cfg.max_mutexes or !self.mutexes[mid].allocated) return RtosError.InvalidArg;
            const slot = &self.mutexes[mid];
            if (slot.owner != invalid_tid or slot.wait_head != invalid_tid) return RtosError.WouldBlock;
            slot.* = .{};
        }

        pub fn lockMutex(self: *Self, mid: MutexId, timeout_ticks: u32) RtosError!void {
            const tid = blk: {
                const irq = cfg_mod.enterCritical();
                defer cfg_mod.exitCritical(irq);
                if (mid >= cfg.max_mutexes or !self.mutexes[mid].allocated) return RtosError.InvalidArg;
                if (!self.started or self.current_tid == invalid_tid) return RtosError.NotStarted;
                if (self.in_isr_depth > 0) return RtosError.InvalidState;

                const cur = self.current_tid;
                const slot = &self.mutexes[mid];

                if (slot.owner == invalid_tid) {
                    try self.tcbs[cur].addHeldMutex(mid);
                    slot.owner = cur;
                    slot.lock_count = 1;
                    return;
                }
                if (slot.owner == cur) {
                    if (!slot.recursive) return RtosError.Deadlock;
                    slot.lock_count += 1;
                    return;
                }
                if (timeout_ticks == cfg_mod.no_wait) return RtosError.WouldBlock;
                if (cur == self.idle_tid) return RtosError.InvalidState;
                if (self.tcbs[cur].held_mutex_count >= cfg.max_held_mutexes_per_thread) return RtosError.OutOfSlots;
                if (self.wouldDeadlockMutex(cur, mid)) return RtosError.Deadlock;
                if (self.pend_switch_hook != null and irq != 0) return RtosError.InvalidState;

                self.tcbs[cur].blocked_on_mutex = mid;
                self.inheritPriorityChain(mid, self.tcbs[cur].effective_priority);
                self.blockCurrentOn(.blocked_mutex, &slot.wait_head, timeout_ticks) catch |err| {
                    self.tcbs[cur].blocked_on_mutex = invalid_mutex_id;
                    if (slot.owner != invalid_tid) self.recalculatePriority(slot.owner);
                    return err;
                };
                break :blk cur;
            };

            if (self.pend_switch_hook != null) {
                const wr = self.tcbs[tid].wait_result;
                if (wr == .timed_out) return RtosError.TimedOut;
                if (wr == .aborted) return RtosError.WaitAborted;
                if (wr == .none) return RtosError.InvalidState;
            }
        }

        pub fn unlockMutex(self: *Self, mid: MutexId) RtosError!void {
            const irq = cfg_mod.enterCritical();
            defer cfg_mod.exitCritical(irq);
            if (mid >= cfg.max_mutexes or !self.mutexes[mid].allocated) {
                return RtosError.InvalidArg;
            }
            if (!self.started or self.current_tid == invalid_tid) return RtosError.NotStarted;
            try self.releaseMutexInternal(mid, self.current_tid, false);
        }

        fn releaseMutexInternal(self: *Self, mid: MutexId, caller: ThreadId, force: bool) RtosError!void {
            const slot = &self.mutexes[mid];
            if (slot.owner != caller) return RtosError.NotOwner;

            if (!force and slot.lock_count > 1) {
                slot.lock_count -= 1;
                return;
            }

            self.tcbs[caller].removeHeldMutex(mid);
            slot.owner = invalid_tid;
            slot.lock_count = 0;

            self.recalculatePriority(caller);

            if (slot.wait_head != invalid_tid) {
                const next_owner = self.wakeOneFrom(&slot.wait_head, .ok).?;
                self.tcbs[next_owner].blocked_on_mutex = invalid_mutex_id;
                self.tcbs[next_owner].addHeldMutex(mid) catch {};
                slot.owner = next_owner;
                slot.lock_count = 1;
                self.recalculatePriority(next_owner);
            }

            self.switch_pending = true;
            self.dispatchIfAllowed();
        }

        fn inheritPriorityChain(self: *Self, start_mid: MutexId, donor_prio: Priority) void {
            var cur_mid = start_mid;
            var depth: usize = 0;
            while (cur_mid != invalid_mutex_id and depth < cfg.max_threads) : (depth += 1) {
                const owner = self.mutexes[cur_mid].owner;
                if (owner == invalid_tid) break;
                const owner_tcb = &self.tcbs[owner];
                if (donor_prio < owner_tcb.effective_priority) {
                    self.applyEffectivePriority(owner, donor_prio);
                    const next_mid = owner_tcb.blocked_on_mutex;
                    if (next_mid != invalid_mutex_id and owner_tcb.state == .blocked_mutex) {
                        self.unlinkWaitNode(&self.mutexes[next_mid].wait_head, owner);
                        self.insertWaitQueuePriority(&self.mutexes[next_mid].wait_head, owner);
                        cur_mid = next_mid;
                        continue;
                    }
                }
                break;
            }
        }

        fn wouldDeadlockMutex(self: *const Self, waiter: ThreadId, target_mid: MutexId) bool {
            var cur_mid = target_mid;
            var depth: usize = 0;
            while (cur_mid != invalid_mutex_id and depth < cfg.max_threads) : (depth += 1) {
                const owner = self.mutexes[cur_mid].owner;
                if (owner == invalid_tid) return false;
                if (owner == waiter) return true;
                if (self.tcbs[owner].state != .blocked_mutex) return false;
                cur_mid = self.tcbs[owner].blocked_on_mutex;
            }
            return false;
        }

        fn recalculatePriority(self: *Self, start_tid: ThreadId) void {
            var cur_tid = start_tid;
            var depth: usize = 0;
            while (cur_tid != invalid_tid and depth < cfg.max_threads) : (depth += 1) {
                const tcb = &self.tcbs[cur_tid];
                var best: Priority = tcb.base_priority;
                for (tcb.held_mutexes[0..tcb.held_mutex_count]) |mid| {
                    const head = self.mutexes[mid].wait_head;
                    if (head != invalid_tid) {
                        const waiter_prio = self.tcbs[head].effective_priority;
                        if (waiter_prio < best) best = waiter_prio;
                    }
                }
                if (best == tcb.effective_priority) break;
                self.applyEffectivePriority(cur_tid, best);
                const next_mid = tcb.blocked_on_mutex;
                if (tcb.state == .blocked_mutex and next_mid != invalid_mutex_id) {
                    self.unlinkWaitNode(&self.mutexes[next_mid].wait_head, cur_tid);
                    self.insertWaitQueuePriority(&self.mutexes[next_mid].wait_head, cur_tid);
                    cur_tid = self.mutexes[next_mid].owner;
                } else {
                    break;
                }
            }
        }

        fn applyEffectivePriority(self: *Self, tid: ThreadId, new_prio: Priority) void {
            const tcb = &self.tcbs[tid];
            const old_prio = tcb.effective_priority;
            if (old_prio == new_prio) return;
            if (tcb.state == .ready) {
                self.removeReady(tid);
                tcb.effective_priority = new_prio;
                self.enqueueReadyTail(tid);
            } else {
                tcb.effective_priority = new_prio;
            }
            if (self.started and self.current_tid != invalid_tid) {
                if (tid == self.current_tid and new_prio > old_prio) {
                    if (self.highestReadyPriority()) |best| {
                        if (best < new_prio) self.switch_pending = true;
                    }
                } else if (new_prio < self.tcbs[self.current_tid].effective_priority) {
                    self.switch_pending = true;
                }
            }
        }

        fn wakeBlockedThread(self: *Self, tid: ThreadId, result: WaitResult) void {
            const tcb = &self.tcbs[tid];
            const prev_state = tcb.state;
            const blocked_mid = tcb.blocked_on_mutex;
            if (prev_state != .sleeping) self.unlinkFromWaitQueue(tid);
            tcb.blocked_on_mutex = invalid_mutex_id;
            tcb.wait_result = result;
            tcb.state = .ready;
            self.enqueueReadyTail(tid);
            if (prev_state == .blocked_mutex and blocked_mid != invalid_mutex_id) {
                const owner = self.mutexes[blocked_mid].owner;
                if (owner != invalid_tid) self.recalculatePriority(owner);
            }
            self.requestSwitchIfHigher(tcb.effective_priority);
        }

        fn handleThreadTimeout(self: *Self, tid: ThreadId) void {
            const res: WaitResult = if (self.tcbs[tid].state == .sleeping) .ok else .timed_out;
            self.wakeBlockedThread(tid, res);
        }

        fn requestSwitchIfHigher(self: *Self, candidate_prio: Priority) void {
            if (!self.started) return;
            if (self.current_tid == invalid_tid or
                self.tcbs[self.current_tid].state != .running or
                candidate_prio < self.tcbs[self.current_tid].effective_priority)
            {
                self.switch_pending = true;
                self.dispatchIfAllowed();
            }
        }

        fn dispatchIfAllowed(self: *Self) void {
            if (!self.started or !self.switch_pending) return;
            if (self.preempt_disable_depth > 0 or self.in_isr_depth > 0) return;
            if (self.pend_switch_hook) |hook| {
                hook();
            } else {
                _ = self.commitSwitch();
            }
        }

        fn enqueueReadyTail(self: *Self, tid: ThreadId) void {
            const prio = self.tcbs[tid].effective_priority;
            const tail = self.ready_tail[prio];
            self.tcbs[tid].ready_prev = tail;
            self.tcbs[tid].ready_next = invalid_tid;
            if (tail != invalid_tid) {
                self.tcbs[tail].ready_next = tid;
            } else {
                self.ready_head[prio] = tid;
            }
            self.ready_tail[prio] = tid;
            self.ready_bitmap |= cfg_mod.priorityMask(prio);
        }

        fn enqueueReadyHead(self: *Self, tid: ThreadId) void {
            const prio = self.tcbs[tid].effective_priority;
            const head = self.ready_head[prio];
            self.tcbs[tid].ready_prev = invalid_tid;
            self.tcbs[tid].ready_next = head;
            if (head != invalid_tid) {
                self.tcbs[head].ready_prev = tid;
            } else {
                self.ready_tail[prio] = tid;
            }
            self.ready_head[prio] = tid;
            self.ready_bitmap |= cfg_mod.priorityMask(prio);
        }

        fn dequeueReadyHead(self: *Self, prio: Priority) ThreadId {
            const head = self.ready_head[prio];
            const next = self.tcbs[head].ready_next;
            self.ready_head[prio] = next;
            if (next != invalid_tid) {
                self.tcbs[next].ready_prev = invalid_tid;
            } else {
                self.ready_tail[prio] = invalid_tid;
                self.ready_bitmap &= ~cfg_mod.priorityMask(prio);
            }
            self.tcbs[head].ready_prev = invalid_tid;
            self.tcbs[head].ready_next = invalid_tid;
            return head;
        }

        fn removeReady(self: *Self, tid: ThreadId) void {
            const prio = self.tcbs[tid].effective_priority;
            const prev = self.tcbs[tid].ready_prev;
            const next = self.tcbs[tid].ready_next;
            if (prev != invalid_tid) {
                self.tcbs[prev].ready_next = next;
            } else {
                self.ready_head[prio] = next;
            }
            if (next != invalid_tid) {
                self.tcbs[next].ready_prev = prev;
            } else {
                self.ready_tail[prio] = prev;
            }
            if (self.ready_head[prio] == invalid_tid) {
                self.ready_bitmap &= ~cfg_mod.priorityMask(prio);
            }
            self.tcbs[tid].ready_prev = invalid_tid;
            self.tcbs[tid].ready_next = invalid_tid;
        }

        fn insertWaitQueuePriority(self: *Self, wait_head: *ThreadId, tid: ThreadId) void {
            const prio = self.tcbs[tid].effective_priority;
            var prev: ThreadId = invalid_tid;
            var cur = wait_head.*;
            while (cur != invalid_tid and self.tcbs[cur].effective_priority <= prio) {
                prev = cur;
                cur = self.tcbs[cur].wait_next;
            }
            self.tcbs[tid].wait_prev = prev;
            self.tcbs[tid].wait_next = cur;
            if (prev != invalid_tid) {
                self.tcbs[prev].wait_next = tid;
            } else {
                wait_head.* = tid;
            }
            if (cur != invalid_tid) {
                self.tcbs[cur].wait_prev = tid;
            }
        }

        fn unlinkWaitNode(self: *Self, wait_head: *ThreadId, tid: ThreadId) void {
            const prev = self.tcbs[tid].wait_prev;
            const next = self.tcbs[tid].wait_next;
            if (prev != invalid_tid) {
                self.tcbs[prev].wait_next = next;
            } else if (wait_head.* == tid) {
                wait_head.* = next;
            }
            if (next != invalid_tid) {
                self.tcbs[next].wait_prev = prev;
            }
            self.tcbs[tid].wait_prev = invalid_tid;
            self.tcbs[tid].wait_next = invalid_tid;
        }

        fn unlinkFromWaitQueue(self: *Self, tid: ThreadId) void {
            if (self.wait_queue_ref[tid]) |head_ptr| {
                self.unlinkWaitNode(head_ptr, tid);
                self.wait_queue_ref[tid] = null;
            }
        }

        fn insertSleepWheel(self: *Self, tid: ThreadId, wake_tick: u64) void {
            const bidx: usize = @intCast(wake_tick & sleep_mask);
            const head = self.sleep_buckets[bidx];
            self.tcbs[tid].wake_tick = wake_tick;
            self.tcbs[tid].in_sleep_wheel = true;
            self.tcbs[tid].sleep_prev = invalid_tid;
            self.tcbs[tid].sleep_next = head;
            if (head != invalid_tid) {
                self.tcbs[head].sleep_prev = tid;
            }
            self.sleep_buckets[bidx] = tid;
        }

        fn removeSleepWheel(self: *Self, tid: ThreadId) void {
            if (!self.tcbs[tid].in_sleep_wheel) return;
            const bidx: usize = @intCast(self.tcbs[tid].wake_tick & sleep_mask);
            const prev = self.tcbs[tid].sleep_prev;
            const next = self.tcbs[tid].sleep_next;
            if (prev != invalid_tid) {
                self.tcbs[prev].sleep_next = next;
            } else {
                self.sleep_buckets[bidx] = next;
            }
            if (next != invalid_tid) {
                self.tcbs[next].sleep_prev = prev;
            }
            self.tcbs[tid].sleep_prev = invalid_tid;
            self.tcbs[tid].sleep_next = invalid_tid;
            self.tcbs[tid].in_sleep_wheel = false;
        }
    };
}
