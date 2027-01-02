//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig `fw_rtos` runtime (`rtos_runtime`) backed by the static ARMv8-M
//! kernel (`scheduler.zig`, `sync.zig`, `tcb.zig`, `timer.zig`). Exposes
//! native Zig thread, synchronization, queue, timer, and pool primitives along
//! with `ra8-target-model` debugger seam symbols (`g_fw_rtos_*`).

pub const std = @import("std");
pub const builtin = @import("builtin");
pub const rtos = @import("fw_rtos");
pub const rtos_options = @import("rtos_options");
pub const cfg_mod = rtos.config;

pub const is_arm = cfg_mod.is_armv8m_target;

pub const runtime_cfg: cfg_mod.KernelConfig = .{
    .max_threads = 24,
    .max_timers = 16,
    .timer_wheel_slots = 32,
    .max_mutexes = 24,
    .max_mpu_regions = 8,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = 1000,
};

/// Alias retained for workspace stacks referencing `rtos_runtime.compat_cfg`.
pub const compat_cfg = runtime_cfg;

pub const Kernel = rtos.Kernel(runtime_cfg);
pub const Port = rtos.Armv8mPort(runtime_cfg);
pub const FwOs = rtos.FwOsRuntime(runtime_cfg);
pub const Sem = rtos.Semaphore(runtime_cfg);
pub const Mutex = rtos.Mutex(runtime_cfg);
pub const EvFlags = rtos.EventFlags(runtime_cfg);

pub const wait_none: u32 = cfg_mod.no_wait;
pub const wait_forever: u32 = cfg_mod.wait_forever;
pub const min_stack_bytes: usize = 200;

pub const ThreadEntry = *const fn (usize) void;
pub const TimerCallback = *const fn (usize) void;

pub const ThreadState = enum(u32) {
    ready = 0,
    completed = 1,
    terminated = 2,
    suspended = 3,
    sleep = 4,
    queue_susp = 5,
    semaphore_susp = 6,
    event_flag = 7,
    mutex_susp = 13,
};

pub const ThreadConfig = struct {
    name: []const u8 = "rtos",
    entry: ThreadEntry,
    arg: usize = 0,
    stack: []u8,
    priority: u32 = 8,
    time_slice_ticks: u32 = 0,
    auto_start: bool = true,
    use_fp: bool = true,
};

/// Native `fw_rtos` thread record, linked into `g_fw_rtos_created_threads`
/// while active so target-model debuggers and EIL probes can inspect live tasks.
pub const Thread = extern struct {
    magic: u32 = 0,
    run_count: u32 = 0,
    stack_ptr: ?*anyopaque = null,
    stack_start: ?*anyopaque = null,
    stack_end: ?*anyopaque = null,
    stack_size: u32 = 0,
    time_slice: u32 = 0,
    priority: u32 = 0,
    state: u32 = @backingInt(ThreadState.terminated),
    entry: ?ThreadEntry = null,
    arg: usize = 0,
    tid: u32 = cfg_mod.invalid_tid,
    created_next: ?*Thread = null,
    created_prev: ?*Thread = null,

    pub fn isActive(self: *const Thread) bool {
        return self.magic == thread_magic and self.tid < runtime_cfg.max_threads;
    }

    pub fn spawn(self: *Thread, cfg: ThreadConfig) cfg_mod.RtosError!void {
        return spawnThread(self, cfg);
    }

    pub fn resumeThread(self: *Thread) cfg_mod.RtosError!void {
        if (!self.isActive()) return error.InvalidArg;
        try kernel.resumeThread(@intCast(self.tid));
        self.state = @backingInt(ThreadState.ready);
    }

    pub fn suspendThread(self: *Thread) cfg_mod.RtosError!void {
        if (!self.isActive()) return error.InvalidArg;
        try kernel.suspendThread(@intCast(self.tid));
        self.state = @backingInt(ThreadState.suspended);
    }

    pub fn terminate(self: *Thread) cfg_mod.RtosError!void {
        if (!self.isActive()) return error.InvalidArg;
        try kernel.terminateThread(@intCast(self.tid));
        self.state = @backingInt(ThreadState.terminated);
    }

    pub fn delete(self: *Thread) cfg_mod.RtosError!void {
        if (!self.isActive()) return error.InvalidArg;
        const tid: cfg_mod.ThreadId = @intCast(self.tid);
        if (tid < runtime_cfg.max_threads) {
            if (kernel.tcbs[tid].state != .terminated) {
                kernel.terminateThread(tid) catch {};
            }
            thread_by_tid[tid] = null;
        }
        unlinkCreatedThread(self);
        self.magic = 0;
        self.tid = cfg_mod.invalid_tid;
        self.state = @backingInt(ThreadState.terminated);
    }

    pub fn setPriority(self: *Thread, new_priority: u32) cfg_mod.RtosError!u32 {
        if (!self.isActive()) return error.InvalidArg;
        const old = self.priority;
        const clamped = clampPriority(new_priority);
        const irq = cfg_mod.enterCritical();
        defer cfg_mod.exitCritical(irq);
        kernel.tcbs[@intCast(self.tid)].base_priority = clamped;
        kernel.tcbs[@intCast(self.tid)].effective_priority = clamped;
        self.priority = new_priority;
        return old;
    }
};

pub const thread_magic: u32 = 0x5A52_5453; // "ZRTS"

pub const max_sems: usize = 24;
pub const max_flags: usize = 16;
pub const max_queues: usize = 16;
pub const max_timers: usize = 16;

pub const QueueSlot = struct {
    in_use: bool = false,
    msg_words: u32 = 0,
    capacity: u32 = 0,
    enqueued: u32 = 0,
    read_idx: u32 = 0,
    write_idx: u32 = 0,
    storage: ?[*]u8 = null,
    send_wait_head: cfg_mod.ThreadId = cfg_mod.invalid_tid,
    recv_wait_head: cfg_mod.ThreadId = cfg_mod.invalid_tid,
};

pub const TimerSlot = struct {
    in_use: bool = false,
    active: bool = false,
    remaining: u32 = 0,
    reschedule: u32 = 0,
    cb: ?TimerCallback = null,
    param: usize = 0,
};

pub var kernel: Kernel = undefined;
pub var kernel_inited: bool = false;
pub var unused_mem: [64]u8 align(8) = @splat(0);

pub var thread_by_tid: [runtime_cfg.max_threads]?*Thread = @splat(null);
pub var wait_head_by_tid: [runtime_cfg.max_threads]cfg_mod.ThreadId = @splat(cfg_mod.invalid_tid);

pub var mutex_objs: [runtime_cfg.max_mutexes]Mutex = undefined;
pub var mutex_used: [runtime_cfg.max_mutexes]bool = @splat(false);

pub var sem_objs: [max_sems]Sem = undefined;
pub var sem_used: [max_sems]bool = @splat(false);

pub var flag_objs: [max_flags]EvFlags = undefined;
pub var flag_used: [max_flags]bool = @splat(false);

pub var queue_objs: [max_queues]QueueSlot = @splat(.{});
pub var timer_objs: [max_timers]TimerSlot = @splat(.{});
pub var active_timer_count: u8 = 0;

pub fn setTimerActive(slot: *TimerSlot, active: bool) void {
    if (slot.active == active) return;
    slot.active = active;
    if (active) active_timer_count += 1 else active_timer_count -= 1;
}

/// Native `fw_rtos` active thread control-block pointer symbol (`ra8-target-model` seam).
pub export var g_fw_rtos_current_thread: ?*Thread = null;
/// Native `fw_rtos` circular list head of created thread control blocks (`ra8-target-model` seam).
pub export var g_fw_rtos_created_threads: ?*Thread = null;
/// Native `fw_rtos` count of created threads in the circular list (`ra8-target-model` seam).
pub export var g_fw_rtos_created_count: u32 = 0;

pub var system_state: u32 = 0;
pub var system_clock: u32 = 0;
/// Idiomatic Zig SysTick readiness flag; updated via `setSystickReady`.
pub var systick_ready: bool = false;

pub fn isSystickReady() bool {
    return systick_ready;
}

pub fn setAppDefine(cb: ?*const fn (first_unused_memory: ?*anyopaque) void) void {
    rtos.hooks.setAppDefine(cb);
}

pub fn setSystickReady(ready: bool) void {
    systick_ready = ready;
    if (comptime rtos_options.has_fw_core) {
        @import("fw_core").time.setRtosTickHook(if (ready) &ra8_rtos_timer_tick else null);
    }
    rtos.hooks.notifySystickReady(ready);
}

comptime {
    if (is_arm) {
        Port.exportContextHandlers();
        FwOs.exportCSymbols();
    }
}

fn linkCreatedThread(tp: *Thread) void {
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (g_fw_rtos_created_threads) |head| {
        const tail = head.created_prev orelse head;
        tp.created_next = head;
        tp.created_prev = tail;
        tail.created_next = tp;
        head.created_prev = tp;
    } else {
        tp.created_next = tp;
        tp.created_prev = tp;
        g_fw_rtos_created_threads = tp;
    }
    g_fw_rtos_created_count +%= 1;
}

fn unlinkCreatedThread(tp: *Thread) void {
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    if (g_fw_rtos_created_count == 0) return;
    if (tp.created_next == tp and tp.created_prev == tp) {
        g_fw_rtos_created_threads = null;
        g_fw_rtos_created_count = 0;
    } else {
        if (tp.created_prev) |prev| prev.created_next = tp.created_next;
        if (tp.created_next) |next| next.created_prev = tp.created_prev;
        if (g_fw_rtos_created_threads == tp) {
            g_fw_rtos_created_threads = tp.created_next;
        }
        g_fw_rtos_created_count -= 1;
    }
    tp.created_next = null;
    tp.created_prev = null;
}

pub fn ensureInit() void {
    if (kernel_inited) return;
    kernel.initInPlace();
    Port.bind(&kernel);
    FwOs.bind(&kernel);
    Port.switch_notify_hook = &onThreadSwitch;
    kernel_inited = true;
}

pub fn resetForTest() void {
    kernel_inited = false;
    thread_by_tid = @splat(null);
    wait_head_by_tid = @splat(cfg_mod.invalid_tid);
    mutex_used = @splat(false);
    sem_used = @splat(false);
    flag_used = @splat(false);
    queue_objs = @splat(.{});
    timer_objs = @splat(.{});
    active_timer_count = 0;
    g_fw_rtos_current_thread = null;
    g_fw_rtos_created_threads = null;
    g_fw_rtos_created_count = 0;
    system_state = 0;
    setSystickReady(false);
    system_clock = 0;
    ensureInit();
}

pub fn onThreadSwitch(new_tid: cfg_mod.ThreadId) void {
    if (new_tid < runtime_cfg.max_threads) {
        const tp = thread_by_tid[new_tid];
        g_fw_rtos_current_thread = tp;
        if (tp) |t| t.run_count +%= 1;
    } else {
        g_fw_rtos_current_thread = null;
    }
}

pub fn clampPriority(prio: u32) cfg_mod.Priority {
    if (prio >= cfg_mod.prio_idle) return cfg_mod.prio_idle - 1;
    return @intCast(prio);
}

pub fn waitTicks(wait_option: u32) u32 {
    if (wait_option == wait_forever) return cfg_mod.wait_forever;
    if (wait_option == wait_none) return cfg_mod.no_wait;
    if (wait_option >= cfg_mod.wait_forever) return cfg_mod.wait_forever - 1;
    return wait_option;
}

fn threadTrampoline(arg_word: usize) void {
    if (arg_word == 0) return;
    const tp: *Thread = @ptrFromInt(arg_word);
    if (tp.entry) |entry_fn| {
        entry_fn(tp.arg);
    }
    tp.state = @backingInt(ThreadState.completed);
}

fn readCpuClkHz() u32 {
    return rtos.hooks.resolveCpuClkHz();
}

pub fn irqDisable() u32 {
    return cfg_mod.enterCritical();
}

pub fn irqRestore(prev: u32) void {
    cfg_mod.exitCritical(prev);
}

pub fn enterKernel() void {
    ensureInit();
    system_state = 1;
    if (comptime is_arm) {
        Port.initLowLevel(readCpuClkHz(), runtime_cfg.tick_hz) catch while (true) asm volatile ("wfi");
    }
    rtos.hooks.invokeAppDefine(&unused_mem);
    system_state = 0;
    setSystickReady(true);
    _ = kernel.start() catch {};
    onThreadSwitch(kernel.current_tid);
    if (comptime is_arm) {
        Port.startFirstThread();
    }
}

fn advanceTimers() void {
    // Fast-path idle 1 kHz ticks: skip critical section and stack frame.
    if (@atomicLoad(u8, &active_timer_count, .monotonic) == 0) return;
    advanceTimersSlow();
}

noinline fn advanceTimersSlow() void {
    const Due = struct { cb: TimerCallback, param: usize };
    var due: [max_timers]Due = undefined;
    var due_n: usize = 0;

    const irq = cfg_mod.enterCritical();
    for (&timer_objs) |*slot| {
        if (!slot.in_use or !slot.active) continue;
        if (slot.remaining > 0) slot.remaining -= 1;
        if (slot.remaining == 0) {
            if (slot.reschedule != 0) {
                slot.remaining = slot.reschedule;
            } else {
                setTimerActive(slot, false);
            }
            if (slot.cb) |f| {
                due[due_n] = .{ .cb = f, .param = slot.param };
                due_n += 1;
            }
        }
    }
    cfg_mod.exitCritical(irq);

    for (due[0..due_n]) |d| d.cb(d.param);
}

pub fn timerInterrupt() void {
    if (!kernel_inited) return;
    system_clock +%= 1;
    advanceTimers();
    if (kernel.started) kernel.tick();
}

pub fn ra8_rtos_timer_tick() void {
    timerInterrupt();
}

pub fn systemState() u32 {
    return system_state;
}

pub fn currentTicks() u32 {
    if (!kernel_inited) return 0;
    return @truncate(kernel.ticks);
}

pub fn setTicks(new_time: u32) void {
    ensureInit();
    const irq = cfg_mod.enterCritical();
    defer cfg_mod.exitCritical(irq);
    kernel.ticks = new_time;
    system_clock = new_time;
}

pub fn sleepTicks(ticks: u32) void {
    if (!kernel_inited or !kernel.started) return;
    kernel.sleep(ticks) catch {};
}

pub fn sleepMs(ms: u32) void {
    sleepTicks(ms);
}

pub fn yield() void {
    if (!kernel_inited or !kernel.started) return;
    kernel.yield() catch {};
}

pub fn currentThread() ?*Thread {
    if (!kernel_inited or !kernel.started) return null;
    const tid = kernel.currentThread() orelse return null;
    return thread_by_tid[tid];
}

pub fn spawnThread(thread: *Thread, cfg: ThreadConfig) cfg_mod.RtosError!void {
    ensureInit();
    if (cfg.stack.len < 128) return error.InvalidStack;

    thread.* = .{
        .magic = thread_magic,
        .stack_start = @ptrCast(cfg.stack.ptr),
        .stack_end = @ptrFromInt(@intFromPtr(cfg.stack.ptr) + cfg.stack.len),
        .stack_size = @intCast(cfg.stack.len),
        .time_slice = cfg.time_slice_ticks,
        .priority = cfg.priority,
        .state = @backingInt(if (cfg.auto_start) ThreadState.ready else ThreadState.suspended),
        .entry = cfg.entry,
        .arg = cfg.arg,
    };

    const tid = kernel.createThread(.{
        .name = cfg.name,
        .entry = &threadTrampoline,
        .arg = @intFromPtr(thread),
        .priority = clampPriority(cfg.priority),
        .stack = cfg.stack,
        .time_slice_ticks = cfg.time_slice_ticks,
        .auto_start = false,
        .use_fp = cfg.use_fp,
    }) catch |err| {
        thread.* = .{};
        return err;
    };

    thread.tid = tid;
    thread_by_tid[tid] = thread;
    linkCreatedThread(thread);
    if (cfg.auto_start) {
        kernel.resumeThread(tid) catch {};
    }
}

pub const sync = @import("runtime_sync.zig");
pub const pool = @import("runtime_pool.zig");

pub const RuntimeError = sync.RuntimeError;
pub const RtMutex = sync.RtMutex;
pub const RtSemaphore = sync.RtSemaphore;
pub const EventFlagsMode = sync.EventFlagsMode;
pub const RtEventFlags = sync.RtEventFlags;
pub const RtQueue = sync.RtQueue;
pub const RtQueueInfo = sync.RtQueueInfo;
pub const RtTimer = sync.RtTimer;
pub const BytePool = pool.BytePool;
pub const BytePoolInfo = pool.BytePoolInfo;
pub const BlockPool = pool.BlockPool;
pub const BlockPoolInfo = pool.BlockPoolInfo;

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const rt = @import("runtime.zig");

    test "rtos_runtime mutex recursive pre-scheduler and started" {
        rt.resetForTest();
        var m: rt.RtMutex = .{};
        try m.init(true);
        try m.lock(rt.wait_forever);
        try m.lock(rt.wait_forever);
        try m.unlock();
        try m.unlock();
        try std.testing.expectError(error.NotOwned, m.unlock());
        try m.deinit();
    }

    test "rtos_runtime semaphore ceiling release and count" {
        rt.resetForTest();
        var s: rt.RtSemaphore = .{};
        try s.init(0);
        try std.testing.expectError(error.WouldBlock, s.acquire(rt.wait_none));
        try s.ceilingRelease(2);
        try s.ceilingRelease(2);
        try std.testing.expectError(error.CeilingExceeded, s.ceilingRelease(2));
        try std.testing.expectEqual(@as(u32, 2), try s.count());
        try s.acquire(rt.wait_none);
        try s.acquire(rt.wait_none);
        try s.deinit();
    }

    test "rtos_runtime event flags AND/OR set and clear" {
        rt.resetForTest();
        var ef: rt.RtEventFlags = .{};
        try ef.init();
        try ef.set(0x05, false);
        const got = try ef.get(0x01, .or_clear, rt.wait_none);
        try std.testing.expectEqual(@as(u32, 0x05), got);
        const rem = try ef.get(0x04, .and_keep, rt.wait_none);
        try std.testing.expectEqual(@as(u32, 0x04), rem);
        try ef.deinit();
    }

    test "rtos_runtime queue send, sendFront, receive, flush, info" {
        rt.resetForTest();
        var q: rt.RtQueue = .{};
        var storage: [64]u32 align(8) = @splat(0);
        try q.init(2, std.mem.sliceAsBytes(&storage));
        const m1 = [2]u32{ 11, 22 };
        const m2 = [2]u32{ 33, 44 };
        try q.send(std.mem.asBytes(&m1), rt.wait_none);
        try q.sendFront(std.mem.asBytes(&m2), rt.wait_none);
        const info = try q.info();
        try std.testing.expectEqual(@as(u32, 2), info.enqueued);
        var out: [2]u32 = @splat(0);
        try q.receive(std.mem.asBytes(&out), rt.wait_none);
        try std.testing.expectEqual(@as(u32, 33), out[0]);
        try std.testing.expectEqual(@as(u32, 44), out[1]);
        try q.flush();
        try std.testing.expectError(error.QueueEmpty, q.receive(std.mem.asBytes(&out), rt.wait_none));
        try q.deinit();
    }

    test "rtos_runtime timers periodic and deactivate" {
        const Ctx = struct {
            var fires: u32 = 0;
            fn cb(param: usize) void {
                fires += @intCast(param);
            }
        };
        rt.resetForTest();
        Ctx.fires = 0;
        var tmr: rt.RtTimer = .{};
        try tmr.init(&Ctx.cb, 3, 2, 2, true);
        rt.timerInterrupt();
        try std.testing.expectEqual(@as(u32, 0), Ctx.fires);
        rt.timerInterrupt();
        try std.testing.expectEqual(@as(u32, 3), Ctx.fires);
        rt.timerInterrupt();
        rt.timerInterrupt();
        try std.testing.expectEqual(@as(u32, 6), Ctx.fires);
        try tmr.deactivate();
        rt.timerInterrupt();
        rt.timerInterrupt();
        try std.testing.expectEqual(@as(u32, 6), Ctx.fires);
        try tmr.deinit();
    }

    test "rtos_runtime byte pool coalesce and block pool" {
        rt.resetForTest();
        var bp: rt.BytePool = .{};
        var arena: [512]u8 align(8) = @splat(0);
        try bp.init(&arena);
        const a = try bp.allocate(64);
        const b = try bp.allocate(64);
        try rt.BytePool.release(a);
        try rt.BytePool.release(b);
        const c = try bp.allocate(128);
        try rt.BytePool.release(c);
        try bp.deinit();

        var blkp: rt.BlockPool = .{};
        var blocks: [256]u8 align(8) = @splat(0);
        try blkp.init(32, &blocks);
        const p1 = try blkp.allocate();
        const p2 = try blkp.allocate();
        try rt.BlockPool.release(p1);
        try rt.BlockPool.release(p2);
        try blkp.deinit();
    }

    test "rtos_runtime rejects busy mutex delete, unaligned byte release, and unaligned queue buffers" {
        rt.resetForTest();
        var m: rt.RtMutex = .{};
        try m.init(true);
        try m.lock(rt.wait_forever);
        try std.testing.expectError(error.Busy, m.deinit());
        try m.unlock();
        try m.deinit();

        var arena: [512]u8 align(8) = @splat(0);
        var bp: rt.BytePool = .{};
        try bp.init(&arena);
        const p = try bp.allocate(32);
        const misaligned: *anyopaque = @ptrFromInt(@intFromPtr(p) + 1);
        try std.testing.expectError(error.InvalidPointer, rt.BytePool.release(misaligned));
        try rt.BytePool.release(p);
        try bp.deinit();

        var q: rt.RtQueue = .{};
        var raw_buf: [65]u8 align(8) = @splat(0);
        try std.testing.expectError(error.InvalidBuffer, q.init(1, raw_buf[1..65]));
    }

    test "rtos_runtime seam symbols track created threads and hooks" {
        const Dummy = struct {
            var systick_states: [4]bool = @splat(false);
            var systick_count: usize = 0;
            fn onSystick(ready: bool) void {
                if (systick_count < systick_states.len) {
                    systick_states[systick_count] = ready;
                    systick_count += 1;
                }
            }
            fn entry(_: usize) void {}
        };

        rt.rtos.hooks.reset();
        defer rt.rtos.hooks.reset();
        Dummy.systick_count = 0;
        rt.rtos.hooks.set(.{ .on_systick_ready = &Dummy.onSystick });

        rt.resetForTest();
        try std.testing.expect(!rt.isSystickReady());
        try std.testing.expectEqual(@as(u32, 0), rt.g_fw_rtos_created_count);
        try std.testing.expectEqual(@as(?*rt.Thread, null), rt.g_fw_rtos_created_threads);

        var stack: [256]u8 align(8) = @splat(0);
        var th: rt.Thread = .{};
        try th.spawn(.{ .name = "t1", .entry = &Dummy.entry, .stack = &stack, .auto_start = false });
        try std.testing.expectEqual(@as(u32, 1), rt.g_fw_rtos_created_count);
        try std.testing.expectEqual(@as(?*rt.Thread, &th), rt.g_fw_rtos_created_threads);

        rt.setSystickReady(true);
        try std.testing.expect(rt.isSystickReady());
        try std.testing.expect(Dummy.systick_count >= 2);
        try std.testing.expectEqual(true, Dummy.systick_states[Dummy.systick_count - 1]);

        try th.delete();
        try std.testing.expectEqual(@as(u32, 0), rt.g_fw_rtos_created_count);
        try std.testing.expectEqual(@as(?*rt.Thread, null), rt.g_fw_rtos_created_threads);
    }
};
