//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic unit tests for synchronization primitives and priority
//! inversion / transitive priority inheritance (`RA8FW-1619`).

const std = @import("std");
const rtos = @import("fw_rtos");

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
