//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Priority-inheritance mutex, multi-thread deadlock cycle detection,
//! transitive unwind on timeout/termination, and starvation-freedom stress
//! suite for `fw_rtos` (`RA8FW-1751`).

const std = @import("std");
const rtos = @import("fw_rtos");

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
