//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The fw_fs library lock (RA8FW-724) with the
//! Exported ABI of `ra8_fs_seams`. ra8_fs_set_lock copies the caller's binding
//! (NULL uninstalls it; a binding missing either callback is rejected and the
//! previous one is kept). lock_acquire/lock_release forward to the
//! installed callbacks and are no-ops while none is installed.

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;

pub const LockFn = *const fn (ctx: ?*anyopaque) void;

/// Mirror of ra8_fs_lock_t: acquire, release, ctx.
pub const Lock = extern struct {
    acquire: ?LockFn,
    release: ?LockFn,
    ctx: ?*anyopaque,
};

const Installed = struct {
    acquire: LockFn,
    release: LockFn,
    ctx: ?*anyopaque,
};

var installed: ?Installed = null;

pub fn lock_acquire() void {
    if (installed) |lock| lock.acquire(lock.ctx);
}

pub fn lock_release() void {
    if (installed) |lock| lock.release(lock.ctx);
}

pub fn ra8_fs_set_lock(lock: ?*const Lock) u16 {
    const binding = lock orelse {
        installed = null;
        return ok;
    };
    const acquire = binding.acquire orelse return err_invalid_arg;
    const release = binding.release orelse return err_invalid_arg;
    installed = .{ .acquire = acquire, .release = release, .ctx = binding.ctx };
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_fs_set_lock and the lock_acquire/release forwarders (RA8FW-724).

    const std = @import("std");
    const fs = @import("root.zig");
    const lock = fs.lock;

    comptime {
        _ = @import("fs_walker_fake.zig"); // C walkers the ported units link against
    }

    var acquires: u32 = 0;
    var releases: u32 = 0;
    var last_ctx: ?*anyopaque = null;
    var cookie: u32 = 0;

    fn fakeAcquire(ctx: ?*anyopaque) void {
        acquires += 1;
        last_ctx = ctx;
    }

    fn fakeRelease(ctx: ?*anyopaque) void {
        releases += 1;
        last_ctx = ctx;
    }

    fn reset() !void {
        try std.testing.expectEqual(lock.ok, lock.ra8_fs_set_lock(null));
        acquires = 0;
        releases = 0;
        last_ctx = null;
    }

    fn binding() lock.Lock {
        return .{ .acquire = &fakeAcquire, .release = &fakeRelease, .ctx = &cookie };
    }

    test "acquire and release are no-ops with no lock installed" {
        try reset();
        lock.lock_acquire();
        lock.lock_release();
        try std.testing.expectEqual(@as(u32, 0), acquires + releases);
    }

    test "an installed lock forwards both calls with its ctx" {
        try reset();
        const b = binding();
        try std.testing.expectEqual(lock.ok, lock.ra8_fs_set_lock(&b));
        lock.lock_acquire();
        try std.testing.expectEqual(@as(u32, 1), acquires);
        try std.testing.expectEqual(@as(?*anyopaque, &cookie), last_ctx);
        lock.lock_release();
        try std.testing.expectEqual(@as(u32, 1), releases);
    }

    test "the binding is copied, so the caller's struct need not outlive the call" {
        try reset();
        var b = binding();
        try std.testing.expectEqual(lock.ok, lock.ra8_fs_set_lock(&b));
        b.acquire = null;
        lock.lock_acquire();
        try std.testing.expectEqual(@as(u32, 1), acquires);
    }

    test "a null acquire or release is rejected and keeps the previous lock" {
        try reset();
        const good = binding();
        try std.testing.expectEqual(lock.ok, lock.ra8_fs_set_lock(&good));
        var bad = binding();
        bad.acquire = null;
        try std.testing.expectEqual(lock.err_invalid_arg, lock.ra8_fs_set_lock(&bad));
        bad = binding();
        bad.release = null;
        try std.testing.expectEqual(lock.err_invalid_arg, lock.ra8_fs_set_lock(&bad));
        lock.lock_acquire();
        try std.testing.expectEqual(@as(u32, 1), acquires);
    }

    test "a null binding uninstalls the lock" {
        try reset();
        const b = binding();
        try std.testing.expectEqual(lock.ok, lock.ra8_fs_set_lock(&b));
        try std.testing.expectEqual(lock.ok, lock.ra8_fs_set_lock(null));
        lock.lock_acquire();
        lock.lock_release();
        try std.testing.expectEqual(@as(u32, 0), acquires + releases);
    }
};
