//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module root for `fw_wdt_supervisor` (no C-ABI exports).

const impl = @import("wdt_supervisor.zig");
pub const ra8_iwdt_adapter = @import("ra8_iwdt_adapter.zig");

pub const IwdtAdapter = ra8_iwdt_adapter.IwdtAdapter;
pub const WdtOps = ra8_iwdt_adapter.WdtOps;
pub const WatchdogKind = ra8_iwdt_adapter.WatchdogKind;
pub const FwRtosHooksAdapter = ra8_iwdt_adapter.FwRtosHooksAdapter;

pub const Error = impl.Error;
pub const NowFn = impl.NowFn;
pub const RefreshFn = impl.RefreshFn;
pub const Cfg = impl.Cfg;
pub const RtosCall = impl.RtosCall;
pub const RtosHooks = impl.RtosHooks;

pub const max_threads = impl.max_threads;
pub const min_stack_bytes = impl.min_stack_bytes;
pub const max_priority = impl.max_priority;
pub const handle_invalid = impl.handle_invalid;

pub const init = impl.init;
pub const deinit = impl.deinit;
pub const registerThread = impl.registerThread;
pub const checkin = impl.checkin;
pub const start = impl.start;
pub const tick = impl.tick;
pub const setNowHook = impl.setNowHook;
pub const setRefreshHook = impl.setRefreshHook;
pub const setRtosHooks = impl.setRtosHooks;
pub const getRtosHooks = impl.getRtosHooks;
pub const forceRtosFailure = impl.forceRtosFailure;
pub const mutexWaitOptionForThread = impl.mutexWaitOptionForThread;

test "init validates stack, priority, refresh period, and double-init" {
    resetHarness();
    defer resetHarness();

    var small: [128]u8 = @splat(0);
    try testing.expectError(error.InvalidArg, sup.init(.{ .stack = &.{}, .priority = 10, .refresh_period_ms = 50 }));
    try testing.expectError(error.InvalidArg, sup.init(.{ .stack = &small, .priority = 10, .refresh_period_ms = 50 }));
    try testing.expectError(error.InvalidArg, sup.init(.{ .stack = &stack_buf, .priority = sup.max_priority + 1, .refresh_period_ms = 50 }));
    try testing.expectError(error.InvalidArg, sup.init(.{ .stack = &stack_buf, .priority = 10, .refresh_period_ms = 0 }));

    try sup.init(validCfg());
    try testing.expectError(error.Busy, sup.init(validCfg()));
}

test "uninitialized calls fail closed" {
    resetHarness();
    try testing.expectError(error.NotInitialized, sup.registerThread("a", 100));
    try testing.expectError(error.NotInitialized, sup.checkin(0));
    try testing.expectError(error.NotInitialized, sup.start());
    try testing.expectError(error.NotInitialized, sup.tick());
}

test "registration cap, invalid deadline, and checkin guards" {
    resetHarness();
    defer resetHarness();
    try sup.init(validCfg());
    sup.setNowHook(testNow);

    try testing.expectError(error.InvalidArg, sup.registerThread("bad", 0));
    try testing.expectError(error.InvalidArg, sup.checkin(sup.max_threads));
    try testing.expectError(error.NotFound, sup.checkin(0));

    var i: u8 = 0;
    while (i < sup.max_threads) : (i += 1) {
        const h = try sup.registerThread("worker", 100);
        try testing.expectEqual(i, h);
    }
    try testing.expectError(error.NoMem, sup.registerThread("overflow", 100));
    try sup.checkin(0);
}

test "tick refreshes while all threads meet deadlines and withholds on expiry" {
    resetHarness();
    defer resetHarness();
    try sup.init(validCfg());
    sup.setNowHook(testNow);

    // No registered threads -> fail-closed (no refresh until threads exist).
    try testing.expect(!try sup.tick());
    try testing.expectEqual(@as(u32, 0), refresh_count);

    fake_now = 100;
    const h = try sup.registerThread("w1", 200);
    fake_now = 250;
    try testing.expect(try sup.tick());
    try testing.expectEqual(@as(u32, 1), refresh_count);

    // Past deadline (100 + 200 = 300 < 301) -> no refresh.
    fake_now = 301;
    try testing.expect(!try sup.tick());
    try testing.expectEqual(@as(u32, 1), refresh_count);

    // Check in again -> refreshes resume.
    try sup.checkin(h);
    fake_now = 450;
    try testing.expect(try sup.tick());
    try testing.expectEqual(@as(u32, 2), refresh_count);
}

test "start, double-start, and host RTOS failure injection" {
    resetHarness();
    defer resetHarness();

    sup.forceRtosFailure(.mutex_create);
    try testing.expectError(error.RtosMutex, sup.init(validCfg()));

    try sup.init(validCfg());
    sup.forceRtosFailure(.mutex_get);
    try testing.expectError(error.RtosMutex, sup.registerThread("a", 100));
    const h = try sup.registerThread("a", 100);

    sup.forceRtosFailure(.mutex_get);
    try testing.expectError(error.RtosMutex, sup.checkin(h));

    sup.forceRtosFailure(.mutex_get);
    try testing.expectError(error.RtosMutex, sup.tick());

    sup.forceRtosFailure(.thread_create);
    try testing.expectError(error.RtosThreadCreate, sup.start());

    try sup.start();
    try testing.expectError(error.Busy, sup.start());
    try testing.expectEqual(@as(u32, 0), sup.mutexWaitOptionForThread(false));
    try testing.expectEqual(@as(u32, 0xFFFFFFFF), sup.mutexWaitOptionForThread(true));
}

test "RtosHooks DI seam routes mutex, thread, and uptime calls" {
    const Fake = struct {
        var init_calls: u32 = 0;
        var deinit_calls: u32 = 0;
        var lock_calls: u32 = 0;
        var unlock_calls: u32 = 0;
        var create_calls: u32 = 0;
        var delete_calls: u32 = 0;
        var now_ms: u32 = 500;

        fn mutexInit(_: *anyopaque, _: bool) u16 {
            init_calls += 1;
            return 0;
        }
        fn mutexDeinit(_: *anyopaque) u16 {
            deinit_calls += 1;
            return 0;
        }
        fn mutexLock(_: *anyopaque, _: u32) u16 {
            lock_calls += 1;
            return 0;
        }
        fn mutexUnlock(_: *anyopaque) u16 {
            unlock_calls += 1;
            return 0;
        }
        fn threadCreate(_: *anyopaque, _: *const fn () void, _: []u8, _: u32) u16 {
            create_calls += 1;
            return 0;
        }
        fn threadDelete(_: *anyopaque) u16 {
            delete_calls += 1;
            return 0;
        }
        fn threadSleep(_: u32) void {}
        fn uptime() u32 {
            return now_ms;
        }
    };

    resetHarness();
    sup.setRtosHooks(.{
        .mutex_init = &Fake.mutexInit,
        .mutex_deinit = &Fake.mutexDeinit,
        .mutex_lock = &Fake.mutexLock,
        .mutex_unlock = &Fake.mutexUnlock,
        .thread_create = &Fake.threadCreate,
        .thread_delete = &Fake.threadDelete,
        .thread_sleep_ms = &Fake.threadSleep,
        .uptime_ms = &Fake.uptime,
    });
    defer {
        sup.deinit();
        sup.setRtosHooks(null);
    }

    try sup.init(validCfg());
    const h = try sup.registerThread("di", 100);
    Fake.now_ms = 550;
    try sup.checkin(h);
    try sup.start();
    try testing.expect(try sup.tick());
    sup.deinit();

    try testing.expectEqual(@as(u32, 1), Fake.init_calls);
    try testing.expectEqual(@as(u32, 1), Fake.deinit_calls);
    try testing.expectEqual(@as(u32, 3), Fake.lock_calls);
    try testing.expectEqual(@as(u32, 3), Fake.unlock_calls);
    try testing.expectEqual(@as(u32, 1), Fake.create_calls);
    try testing.expectEqual(@as(u32, 1), Fake.delete_calls);
}

const std = @import("std");
const testing = std.testing;
const sup = @This();

var fake_now: u32 = 0;
var refresh_count: u32 = 0;
var stack_buf: [2048]u8 align(8) = @splat(0);

fn testNow() u32 {
    return fake_now;
}

fn testRefresh() void {
    refresh_count += 1;
}

fn validCfg() sup.Cfg {
    return .{
        .stack = &stack_buf,
        .priority = 10,
        .refresh_period_ms = 50,
        .refresh = testRefresh,
    };
}

fn resetHarness() void {
    sup.deinit();
    sup.forceRtosFailure(.none);
    fake_now = 0;
    refresh_count = 0;
}

test {
    std.testing.refAllDecls(ra8_iwdt_adapter);
}
