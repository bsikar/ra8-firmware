//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic host unit tests for the static Zig RTOS scheduler, `@clz`
//! ready bitmap, FIFO/round-robin time-slicing, hashed SysTick timer wheel,
//! SysTick reload arithmetic, and ARMv8-M stack frame builder (`RA8FW-1619`).

const std = @import("std");
const rtos = @import("fw_rtos");

const test_cfg = rtos.KernelConfig{
    .max_threads = 16,
    .max_timers = 16,
    .timer_wheel_slots = 16,
    .max_mutexes = 8,
};

const TestKernel = rtos.Kernel(test_cfg);

test "clz ready bitmap selects highest priority across all 32 levels" {
    var k = TestKernel.init();
    const low = try k.createThread(.{ .name = "low", .priority = 28 });
    const mid = try k.createThread(.{ .name = "mid", .priority = 12 });
    const high = try k.createThread(.{ .name = "high", .priority = 0 });

    try std.testing.expectEqual(@as(?rtos.Priority, 0), k.highestReadyPriority());
    try std.testing.expectEqual(high, try k.start());

    try k.suspendThread(high);
    try std.testing.expectEqual(@as(?rtos.ThreadId, mid), k.currentThread());

    try k.suspendThread(mid);
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());

    try k.suspendThread(low);
    try std.testing.expectEqual(@as(?rtos.ThreadId, k.idle_tid), k.currentThread());

    // Resuming high preempts idle immediately.
    try k.resumeThread(high);
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());
}

test "strict priority preemption preserves preempted thread at queue head" {
    var k = TestKernel.init();
    const a = try k.createThread(.{ .name = "a", .priority = 16 });
    const b = try k.createThread(.{ .name = "b", .priority = 16 });
    const urgent = try k.createThread(.{ .name = "urgent", .priority = 4, .auto_start = false });

    try std.testing.expectEqual(a, try k.start());
    try std.testing.expectEqual(@as(?rtos.ThreadId, a), k.currentThread());

    // Urgent preempts `a`. `a` must stay ahead of `b` in priority-16 queue.
    try k.resumeThread(urgent);
    try std.testing.expectEqual(@as(?rtos.ThreadId, urgent), k.currentThread());

    try k.sleep(2);
    try std.testing.expectEqual(@as(?rtos.ThreadId, a), k.currentThread());

    // Voluntary yield rotates `a` behind `b`.
    try k.yield();
    try std.testing.expectEqual(@as(?rtos.ThreadId, b), k.currentThread());

    // After 2 ticks `urgent` wakes and preempts `b`.
    k.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, b), k.currentThread());
    k.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, urgent), k.currentThread());
}

test "FIFO runs to completion when time_slice_ticks == 0, RR rotates when > 0" {
    // FIFO check (time_slice_ticks == 0).
    var k_fifo = TestKernel.init();
    const f1 = try k_fifo.createThread(.{ .name = "f1", .priority = 16, .time_slice_ticks = 0 });
    _ = try k_fifo.createThread(.{ .name = "f2", .priority = 16, .time_slice_ticks = 0 });
    try std.testing.expectEqual(f1, try k_fifo.start());
    for (0..25) |_| k_fifo.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, f1), k_fifo.currentThread());

    // Round-robin check (time_slice_ticks == 3 across 3 equal-priority threads).
    var k_rr = TestKernel.init();
    const r1 = try k_rr.createThread(.{ .name = "r1", .priority = 16, .time_slice_ticks = 3 });
    const r2 = try k_rr.createThread(.{ .name = "r2", .priority = 16, .time_slice_ticks = 3 });
    const r3 = try k_rr.createThread(.{ .name = "r3", .priority = 16, .time_slice_ticks = 3 });
    try std.testing.expectEqual(r1, try k_rr.start());

    k_rr.tick();
    k_rr.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, r1), k_rr.currentThread());
    k_rr.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, r2), k_rr.currentThread());

    for (0..3) |_| k_rr.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, r3), k_rr.currentThread());

    for (0..3) |_| k_rr.tick();
    try std.testing.expectEqual(@as(?rtos.ThreadId, r1), k_rr.currentThread());
}

test "preemption lock defers context switch until outermost unlock" {
    var k = TestKernel.init();
    const low = try k.createThread(.{ .name = "low", .priority = 20 });
    const high = try k.createThread(.{ .name = "high", .priority = 5, .auto_start = false });

    try std.testing.expectEqual(low, try k.start());

    k.lockPreemption();
    k.lockPreemption();
    try k.resumeThread(high);
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());

    k.unlockPreemption();
    try std.testing.expectEqual(@as(?rtos.ThreadId, low), k.currentThread());

    k.unlockPreemption();
    try std.testing.expectEqual(@as(?rtos.ThreadId, high), k.currentThread());
}

var timer_hits: [4]u32 = .{ 0, 0, 0, 0 };
var last_fire_tick: [4]u64 = .{ 0, 0, 0, 0 };

fn recordTimerHit(arg: usize, now_ticks: u64) void {
    timer_hits[arg] += 1;
    last_fire_tick[arg] = now_ticks;
}

test "hashed SysTick timer wheel handles one-shot, periodic, stop, and multi-revolution delays" {
    timer_hits = .{ 0, 0, 0, 0 };
    last_fire_tick = .{ 0, 0, 0, 0 };

    var k = TestKernel.init();
    _ = try k.start();

    // One-shot exceeding wheel_slots (16): delay 21 ticks.
    const oneshot = try k.timer_wheel.create(0, false, &recordTimerHit, 0);
    try k.timer_wheel.start(oneshot, 21);

    // Periodic every 5 ticks.
    const periodic = try k.timer_wheel.create(5, true, &recordTimerHit, 1);
    try k.timer_wheel.start(periodic, 5);

    // Cancelled before expiry.
    const cancelled = try k.timer_wheel.create(0, false, &recordTimerHit, 2);
    try k.timer_wheel.start(cancelled, 4);

    for (1..26) |t| {
        if (t == 3) try k.timer_wheel.stop(cancelled);
        k.tick();
    }

    try std.testing.expectEqual(@as(u32, 1), timer_hits[0]);
    try std.testing.expectEqual(@as(u64, 21), last_fire_tick[0]);
    try std.testing.expect(!k.timer_wheel.isActive(oneshot));

    try std.testing.expectEqual(@as(u32, 5), timer_hits[1]);
    try std.testing.expectEqual(@as(u64, 25), last_fire_tick[1]);
    try std.testing.expect(k.timer_wheel.isActive(periodic));

    try std.testing.expectEqual(@as(u32, 0), timer_hits[2]);
}

test "SysTick reload math and millisecond conversion match ARMv8-M 24-bit limits" {
    // 1 GHz RA8D2 CPUCLK0 @ 1 kHz -> 999,999
    try std.testing.expectEqual(@as(u32, 999_999), try rtos.timer.systickReloadFor(1_000_000_000, 1000));
    // 8 MHz MOCO @ 1 kHz -> 7,999
    try std.testing.expectEqual(@as(u32, 7_999), try rtos.timer.systickReloadFor(8_000_000, 1000));
    // Zero clock or tick rejected.
    try std.testing.expectError(rtos.RtosError.InvalidArg, rtos.timer.systickReloadFor(0, 1000));
    try std.testing.expectError(rtos.RtosError.InvalidArg, rtos.timer.systickReloadFor(1_000_000, 0));
    // Clock slower than tick rate rejected.
    try std.testing.expectError(rtos.RtosError.InvalidArg, rtos.timer.systickReloadFor(500, 1000));
    // Reload > 24-bit 0x00FFFFFF rejected.
    try std.testing.expectError(rtos.RtosError.OutOfRange, rtos.timer.systickReloadFor(100_000_000, 1));

    // ms <-> ticks conversion.
    try std.testing.expectEqual(rtos.config.no_wait, rtos.config.msToTicks(0, 1000));
    try std.testing.expectEqual(rtos.config.wait_forever, rtos.config.msToTicks(rtos.config.wait_forever, 1000));
    try std.testing.expectEqual(@as(u32, 1), rtos.config.msToTicks(1, 100));
    try std.testing.expectEqual(@as(u32, 250), rtos.config.ticksToMs(250, 1000));
}

test "ARMv8-M initial stack frame, PSPLIM, EXC_RETURN, and SVC decoder" {
    var stack_buf: [256]u8 align(8) = undefined;
    const res = try rtos.tcb.initStackFrame(&stack_buf, 0x0800_1235, 0xCAFE_BABE, 0x0800_0100, false);

    try std.testing.expectEqual(@intFromPtr(&stack_buf), res.stack_limit);
    try std.testing.expect((res.stack_limit & 7) == 0);
    try std.testing.expect(res.sp > res.stack_limit);

    const frame_off = res.sp - @intFromPtr(&stack_buf);
    const frame = std.mem.bytesToValue(
        rtos.tcb.InitialFrame,
        stack_buf[frame_off .. frame_off + @sizeOf(rtos.tcb.InitialFrame)],
    );
    try std.testing.expectEqual(@as(u32, 0x0800_1234), frame.hw.pc);
    try std.testing.expectEqual(@as(u32, 0xCAFE_BABE), frame.hw.r0);
    try std.testing.expectEqual(@as(u32, 0x0800_0101), frame.hw.lr);
    try std.testing.expectEqual(rtos.tcb.initial_xpsr, frame.hw.xpsr);
    try std.testing.expectEqual(rtos.tcb.ExcReturn.thread_psp_basic, frame.sw.exc_return);

    // Undersized stack rejected.
    var tiny: [64]u8 = undefined;
    try std.testing.expectError(rtos.RtosError.InvalidStack, rtos.tcb.initStackFrame(&tiny, 0x1000, 0, 0x2000, false));

    // EXC_RETURN & SVC decoding helpers.
    try std.testing.expect(!rtos.tcb.ExcReturn.hasExtendedFpFrame(rtos.tcb.ExcReturn.thread_psp_basic));
    try std.testing.expect(rtos.tcb.ExcReturn.hasExtendedFpFrame(rtos.tcb.ExcReturn.thread_psp_fp));
    try std.testing.expectEqual(@as(?u8, 2), rtos.arch_armv8m.decodeSvcImmediate(0xDF02));
    try std.testing.expectEqual(@as(?u8, null), rtos.arch_armv8m.decodeSvcImmediate(0xBF00));
    try std.testing.expectEqual(@as(u32, 0x2), rtos.arch_armv8m.computeControlWord(.privileged));
    try std.testing.expectEqual(@as(u32, 0x3), rtos.arch_armv8m.computeControlWord(.unprivileged));
}

test "uptimeMs wraps smoothly across 2^32 ticks for non-1kHz tick rates" {
    const FastKernel = rtos.Kernel(.{
        .max_threads = 4,
        .max_timers = 4,
        .timer_wheel_slots = 8,
        .max_mutexes = 2,
        .tick_hz = 2000,
    });
    var k2k = FastKernel.init();
    k2k.ticks = (@as(u64, 1) << 32) - 2;
    const before = k2k.uptimeMs();
    k2k.ticks = (@as(u64, 1) << 32) + 2;
    const after = k2k.uptimeMs();
    try std.testing.expectEqual(@as(u32, 2), after -% before);

    const SlowKernel = rtos.Kernel(.{
        .max_threads = 4,
        .max_timers = 4,
        .timer_wheel_slots = 8,
        .max_mutexes = 2,
        .tick_hz = 100,
    });
    var k100 = SlowKernel.init();
    k100.ticks = 0x2000_0000; // 5368709120 ms -> wraps to 0x4000_0000 ms (not saturated 0xFFFF_FFFF)
    try std.testing.expectEqual(@as(u32, 0x4000_0000), k100.uptimeMs());
}

test "TimerWheel advanceTick handles reentrant destroy, stop, and restart of same-tick peer" {
    const Wheel = rtos.TimerWheel(test_cfg);
    const Ctx = struct {
        wheel: *Wheel,
        victim_destroy: rtos.config.TimerId = rtos.config.invalid_timer_id,
        victim_restart: rtos.config.TimerId = rtos.config.invalid_timer_id,
        killer_hits: u32 = 0,
        victim_destroy_hits: u32 = 0,
        victim_restart_hits: u32 = 0,

        fn onKiller(arg: usize, _: u64) void {
            const self: *@This() = @ptrFromInt(arg);
            self.killer_hits += 1;
            self.wheel.destroy(self.victim_destroy) catch {};
            self.wheel.start(self.victim_restart, 3) catch {};
        }

        fn onDestroyVictim(arg: usize, _: u64) void {
            const self: *@This() = @ptrFromInt(arg);
            self.victim_destroy_hits += 1;
        }

        fn onRestartVictim(arg: usize, _: u64) void {
            const self: *@This() = @ptrFromInt(arg);
            self.victim_restart_hits += 1;
        }
    };

    var wheel = Wheel.init();
    var ctx = Ctx{ .wheel = &wheel };

    // Insert victims first, killer last so killer sits at bucket head and fires first on tick 2.
    ctx.victim_destroy = try wheel.create(2, true, &Ctx.onDestroyVictim, @intFromPtr(&ctx));
    ctx.victim_restart = try wheel.create(0, false, &Ctx.onRestartVictim, @intFromPtr(&ctx));
    const killer = try wheel.create(0, false, &Ctx.onKiller, @intFromPtr(&ctx));

    try wheel.start(ctx.victim_destroy, 2);
    try wheel.start(ctx.victim_restart, 2);
    try wheel.start(killer, 2);

    _ = wheel.advanceTick(); // tick 1
    const fired2 = wheel.advanceTick(); // tick 2: only killer should fire
    try std.testing.expectEqual(@as(u32, 1), fired2);
    try std.testing.expectEqual(@as(u32, 1), ctx.killer_hits);
    try std.testing.expectEqual(@as(u32, 0), ctx.victim_destroy_hits);
    try std.testing.expectEqual(@as(u32, 0), ctx.victim_restart_hits);
    try std.testing.expect(!wheel.isActive(ctx.victim_destroy));
    try std.testing.expect(!wheel.slots[ctx.victim_destroy].active);
    try std.testing.expect(wheel.isActive(ctx.victim_restart));

    // Advance 3 more ticks (tick 3, 4, 5): restarted victim fires cleanly at tick 5.
    _ = wheel.advanceTick();
    _ = wheel.advanceTick();
    try std.testing.expectEqual(@as(u32, 0), ctx.victim_restart_hits);
    _ = wheel.advanceTick();
    try std.testing.expectEqual(@as(u32, 1), ctx.victim_restart_hits);
    try std.testing.expectEqual(@as(u32, 0), ctx.victim_destroy_hits);
}

test "abortWait wakes sleeping thread cleanly with aborted result" {
    var k = TestKernel.init();
    const sleeper = try k.createThread(.{ .name = "sleeper", .priority = 8 });
    const bg = try k.createThread(.{ .name = "bg", .priority = 20 });
    try std.testing.expectEqual(sleeper, try k.start());

    try k.sleep(50);
    try std.testing.expectEqual(@as(?rtos.ThreadId, bg), k.currentThread());
    try std.testing.expect((try k.tcbConst(sleeper)).in_sleep_wheel);

    try k.abortWait(sleeper);
    try std.testing.expectEqual(@as(?rtos.ThreadId, sleeper), k.currentThread());
    try std.testing.expectEqual(rtos.config.WaitResult.aborted, (try k.tcbConst(sleeper)).wait_result);
    try std.testing.expect(!(try k.tcbConst(sleeper)).in_sleep_wheel);
}
