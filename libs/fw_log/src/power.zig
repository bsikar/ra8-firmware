//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic system power-state governor (`RA8FW-1816`) managing
//! `Active`, `LightSleep`, `DeepSleep`, and `Hibernation` transitions with
//! fixed-capacity refcounted wake-locks and zero heap allocation.

const std = @import("std");

pub const max_wake_locks: usize = 16;
pub const max_lock_name_len: usize = 24;

comptime {
    if (max_wake_locks > std.math.maxInt(WakeLockId)) {
        @compileError("max_wake_locks exceeds WakeLockId range");
    }
}

pub const PowerState = enum(u8) {
    active = 0,
    light_sleep = 1,
    deep_sleep = 2,
    hibernation = 3,

    pub const count: usize = 4;

    pub fn name(self: PowerState) []const u8 {
        return switch (self) {
            .active => "Active",
            .light_sleep => "LightSleep",
            .deep_sleep => "DeepSleep",
            .hibernation => "Hibernation",
        };
    }

    pub fn shallower(a: PowerState, b: PowerState) PowerState {
        return if (@backingInt(a) <= @backingInt(b)) a else b;
    }
};

pub const WakeReason = enum(u8) {
    none = 0,
    irq = 1,
    timer = 2,
    rtc = 3,
    gpio = 4,
    usb = 5,
    wake_lock = 6,
    policy_change = 7,
};

pub const WakeLockId = u8;

pub const Error = error{
    LockTableFull,
    InvalidLockId,
    LockStillHeld,
    RefcountOverflow,
    RefcountUnderflow,
    InvalidPolicy,
};

pub const Policy = struct {
    light_sleep_idle_us: u64 = 10_000,
    deep_sleep_idle_us: u64 = 250_000,
    hibernation_idle_us: u64 = 5_000_000,
    max_sleep_state: PowerState = .hibernation,

    pub fn validate(self: Policy) Error!void {
        if (self.light_sleep_idle_us > self.deep_sleep_idle_us) return error.InvalidPolicy;
        if (self.deep_sleep_idle_us > self.hibernation_idle_us) return error.InvalidPolicy;
    }
};

pub const Hooks = struct {
    ctx: ?*anyopaque = null,
    /// Called before entering a deeper sleep state. Returning `false` vetoes the transition.
    prepareFn: ?*const fn (ctx: ?*anyopaque, from: PowerState, to: PowerState) bool = null,
    /// Called when committing a transition to a sleep state.
    enterFn: ?*const fn (ctx: ?*anyopaque, state: PowerState) void = null,
    /// Called when waking back to `Active`.
    resumeFn: ?*const fn (ctx: ?*anyopaque, from: PowerState, reason: WakeReason) void = null,
};

pub const WakeLockSlot = struct {
    in_use: bool = false,
    min_state: PowerState = .active,
    refcount: u16 = 0,
    name_len: u8 = 0,
    name_buf: [max_lock_name_len]u8 = @splat(0),
    total_acquires: u32 = 0,
    held_since_us: u64 = 0,
    total_held_us: u64 = 0,

    pub fn name(self: *const WakeLockSlot) []const u8 {
        const n: usize = @min(@as(usize, self.name_len), max_lock_name_len);
        return self.name_buf[0..n];
    }
};

pub const StepResult = struct {
    previous: PowerState,
    current: PowerState,
    target: PowerState,
    transitioned: bool,
    vetoed: bool,
};

pub const Governor = struct {
    policy: Policy = .{},
    hooks: Hooks = .{},
    state: PowerState = .active,
    state_entered_us: u64 = 0,
    last_wake_reason: WakeReason = .none,
    locks: [max_wake_locks]WakeLockSlot = @splat(.{}),
    residency_us: [PowerState.count]u64 = @splat(0),
    transitions: [PowerState.count]u32 = @splat(0),
    veto_count: u32 = 0,

    pub fn init(policy: Policy, hooks: Hooks, now_us: u64) Error!Governor {
        try policy.validate();
        return .{
            .policy = policy,
            .hooks = hooks,
            .state_entered_us = now_us,
        };
    }

    pub fn setPolicy(self: *Governor, policy: Policy, now_us: u64) Error!void {
        try policy.validate();
        self.policy = policy;
        const cap = self.deepestAllowedState();
        if (@backingInt(self.state) > @backingInt(cap)) {
            self.wake(now_us, .policy_change);
        }
    }

    pub fn registerLock(self: *Governor, name: []const u8, min_state: PowerState) Error!WakeLockId {
        for (&self.locks, 0..) |*slot, idx| {
            if (!slot.in_use) {
                slot.* = .{
                    .in_use = true,
                    .min_state = min_state,
                    .name_len = @intCast(@min(name.len, max_lock_name_len)),
                };
                @memcpy(slot.name_buf[0..slot.name_len], name[0..slot.name_len]);
                return @intCast(idx);
            }
        }
        return error.LockTableFull;
    }

    pub fn unregisterLock(self: *Governor, id: WakeLockId) Error!void {
        const slot = try self.slotMut(id);
        if (slot.refcount != 0) return error.LockStillHeld;
        slot.* = .{};
    }

    pub fn acquire(self: *Governor, id: WakeLockId, now_us: u64) Error!u16 {
        const slot = try self.slotMut(id);
        if (slot.refcount == std.math.maxInt(u16)) return error.RefcountOverflow;
        if (slot.refcount == 0) {
            slot.held_since_us = now_us;
        }
        slot.refcount += 1;
        slot.total_acquires +|= 1;

        if (@backingInt(self.state) > @backingInt(slot.min_state)) {
            self.wake(now_us, .wake_lock);
        }
        return slot.refcount;
    }

    pub fn release(self: *Governor, id: WakeLockId, now_us: u64) Error!u16 {
        const slot = try self.slotMut(id);
        if (slot.refcount == 0) return error.RefcountUnderflow;
        slot.refcount -= 1;
        if (slot.refcount == 0 and now_us >= slot.held_since_us) {
            slot.total_held_us +|= now_us - slot.held_since_us;
        }
        return slot.refcount;
    }

    pub fn lockInfo(self: *const Governor, id: WakeLockId) Error!WakeLockSlot {
        if (id >= max_wake_locks or !self.locks[id].in_use) return error.InvalidLockId;
        return self.locks[id];
    }

    pub fn activeLockCount(self: *const Governor) usize {
        var n: usize = 0;
        for (self.locks) |slot| {
            if (slot.in_use and slot.refcount > 0) n += 1;
        }
        return n;
    }

    pub fn deepestAllowedState(self: *const Governor) PowerState {
        var allowed = self.policy.max_sleep_state;
        for (self.locks) |slot| {
            if (slot.in_use and slot.refcount > 0) {
                allowed = PowerState.shallower(allowed, slot.min_state);
            }
        }
        return allowed;
    }

    pub fn evaluateTarget(self: *const Governor, idle_us: u64) PowerState {
        const desired: PowerState = if (idle_us >= self.policy.hibernation_idle_us)
            .hibernation
        else if (idle_us >= self.policy.deep_sleep_idle_us)
            .deep_sleep
        else if (idle_us >= self.policy.light_sleep_idle_us)
            .light_sleep
        else
            .active;
        return PowerState.shallower(desired, self.deepestAllowedState());
    }

    pub fn stepIdle(self: *Governor, now_us: u64, idle_us: u64) StepResult {
        const prev = self.state;
        const target = self.evaluateTarget(idle_us);
        if (target == prev) {
            return .{
                .previous = prev,
                .current = prev,
                .target = target,
                .transitioned = false,
                .vetoed = false,
            };
        }

        if (@backingInt(target) > @backingInt(prev)) {
            if (self.hooks.prepareFn) |prepare| {
                if (!prepare(self.hooks.ctx, prev, target)) {
                    self.veto_count +|= 1;
                    return .{
                        .previous = prev,
                        .current = prev,
                        .target = target,
                        .transitioned = false,
                        .vetoed = true,
                    };
                }
            }
            self.recordResidency(now_us);
            self.state = target;
            self.state_entered_us = now_us;
            self.transitions[@backingInt(target)] +|= 1;
            if (self.hooks.enterFn) |enter| {
                enter(self.hooks.ctx, target);
            }
            return .{
                .previous = prev,
                .current = target,
                .target = target,
                .transitioned = true,
                .vetoed = false,
            };
        }

        // Shallowing due to shorter idle_us returns to active cleanly.
        self.wake(now_us, .policy_change);
        return .{
            .previous = prev,
            .current = self.state,
            .target = target,
            .transitioned = prev != self.state,
            .vetoed = false,
        };
    }

    pub fn wake(self: *Governor, now_us: u64, reason: WakeReason) void {
        if (self.state == .active) return;
        const from = self.state;
        self.recordResidency(now_us);
        self.state = .active;
        self.state_entered_us = now_us;
        self.last_wake_reason = reason;
        self.transitions[@backingInt(PowerState.active)] +|= 1;
        if (self.hooks.resumeFn) |resume_fn| {
            resume_fn(self.hooks.ctx, from, reason);
        }
    }

    pub fn residencyUs(self: *const Governor, state: PowerState) u64 {
        return self.residency_us[@backingInt(state)];
    }

    pub fn transitionCount(self: *const Governor, state: PowerState) u32 {
        return self.transitions[@backingInt(state)];
    }

    fn recordResidency(self: *Governor, now_us: u64) void {
        if (now_us >= self.state_entered_us) {
            self.residency_us[@backingInt(self.state)] +|= now_us - self.state_entered_us;
        }
    }

    fn slotMut(self: *Governor, id: WakeLockId) Error!*WakeLockSlot {
        if (id >= max_wake_locks or !self.locks[id].in_use) return error.InvalidLockId;
        return &self.locks[id];
    }
};

const HookRecorder = struct {
    allow_prepare: bool = true,
    entered: [8]PowerState = @splat(.active),
    entered_len: usize = 0,
    resumed_count: usize = 0,
    last_reason: WakeReason = .none,

    fn prepare(ctx: ?*anyopaque, _: PowerState, _: PowerState) bool {
        const ptr = ctx orelse return false;
        const self: *HookRecorder = @ptrCast(@alignCast(ptr));
        return self.allow_prepare;
    }

    fn enter(ctx: ?*anyopaque, state: PowerState) void {
        const ptr = ctx orelse return;
        const self: *HookRecorder = @ptrCast(@alignCast(ptr));
        if (self.entered_len < self.entered.len) {
            self.entered[self.entered_len] = state;
            self.entered_len += 1;
        }
    }

    fn onResume(ctx: ?*anyopaque, _: PowerState, reason: WakeReason) void {
        const ptr = ctx orelse return;
        const self: *HookRecorder = @ptrCast(@alignCast(ptr));
        self.resumed_count += 1;
        self.last_reason = reason;
    }

    fn hooks(self: *HookRecorder) Hooks {
        return .{ .ctx = self, .prepareFn = prepare, .enterFn = enter, .resumeFn = onResume };
    }
};

test "governor transitions through all four states deterministically" {
    var rec = HookRecorder{};
    var gov = try Governor.init(.{
        .light_sleep_idle_us = 1_000,
        .deep_sleep_idle_us = 10_000,
        .hibernation_idle_us = 100_000,
    }, rec.hooks(), 0);

    try std.testing.expectEqual(PowerState.active, gov.stepIdle(500, 500).current);
    const s1 = gov.stepIdle(1_000, 1_000);
    try std.testing.expect(s1.transitioned);
    try std.testing.expectEqual(PowerState.light_sleep, s1.current);

    const s2 = gov.stepIdle(11_000, 10_000);
    try std.testing.expect(s2.transitioned);
    try std.testing.expectEqual(PowerState.deep_sleep, s2.current);

    const s3 = gov.stepIdle(111_000, 100_000);
    try std.testing.expect(s3.transitioned);
    try std.testing.expectEqual(PowerState.hibernation, s3.current);

    gov.wake(161_000, .rtc);
    try std.testing.expectEqual(PowerState.active, gov.state);
    try std.testing.expectEqual(@as(usize, 1), rec.resumed_count);
    try std.testing.expectEqual(WakeReason.rtc, rec.last_reason);
    try std.testing.expectEqual(@as(u64, 10_000), gov.residencyUs(.light_sleep));
    try std.testing.expectEqual(@as(u64, 100_000), gov.residencyUs(.deep_sleep));
    try std.testing.expectEqual(@as(u64, 50_000), gov.residencyUs(.hibernation));
}

test "refcounted wake-locks bound sleep depth and reject underflow" {
    var gov = try Governor.init(.{
        .light_sleep_idle_us = 1_000,
        .deep_sleep_idle_us = 5_000,
        .hibernation_idle_us = 20_000,
    }, .{}, 0);

    const usb_lock = try gov.registerLock("usb_cdc", .active);
    const ble_lock = try gov.registerLock("ble_adv", .light_sleep);

    try std.testing.expectEqual(@as(u16, 1), try gov.acquire(usb_lock, 100));
    try std.testing.expectEqual(@as(u16, 2), try gov.acquire(usb_lock, 200));
    try std.testing.expectEqual(PowerState.active, gov.evaluateTarget(100_000));

    try std.testing.expectError(error.LockStillHeld, gov.unregisterLock(usb_lock));
    try std.testing.expectEqual(@as(u16, 1), try gov.release(usb_lock, 300));
    try std.testing.expectEqual(PowerState.active, gov.evaluateTarget(100_000));

    _ = try gov.acquire(ble_lock, 350);
    try std.testing.expectEqual(@as(u16, 0), try gov.release(usb_lock, 400));
    try std.testing.expectEqual(PowerState.light_sleep, gov.evaluateTarget(100_000));

    try std.testing.expectError(error.RefcountUnderflow, gov.release(usb_lock, 500));
    try std.testing.expectEqual(@as(u16, 0), try gov.release(ble_lock, 600));
    try std.testing.expectEqual(PowerState.hibernation, gov.evaluateTarget(100_000));
}

test "prepare veto keeps governor in previous state" {
    var rec = HookRecorder{ .allow_prepare = false };
    var gov = try Governor.init(.{
        .light_sleep_idle_us = 100,
        .deep_sleep_idle_us = 200,
        .hibernation_idle_us = 300,
    }, rec.hooks(), 0);

    const res = gov.stepIdle(500, 500);
    try std.testing.expect(res.vetoed);
    try std.testing.expect(!res.transitioned);
    try std.testing.expectEqual(PowerState.active, res.current);
    try std.testing.expectEqual(@as(u32, 1), gov.veto_count);
}

test "governor rejects invalid policy, table overflow, and null hook ctx safely" {
    try std.testing.expectError(error.InvalidPolicy, Governor.init(.{
        .light_sleep_idle_us = 500,
        .deep_sleep_idle_us = 100,
        .hibernation_idle_us = 1000,
    }, .{}, 0));

    var gov = try Governor.init(.{
        .light_sleep_idle_us = 100,
        .deep_sleep_idle_us = 200,
        .hibernation_idle_us = 300,
    }, .{
        .ctx = null,
        .prepareFn = HookRecorder.prepare,
        .enterFn = HookRecorder.enter,
        .resumeFn = HookRecorder.onResume,
    }, 0);
    const vetoed = gov.stepIdle(500, 500);
    try std.testing.expect(vetoed.vetoed);

    for (0..max_wake_locks) |_| {
        _ = try gov.registerLock("lock", .light_sleep);
    }
    try std.testing.expectError(error.LockTableFull, gov.registerLock("overflow", .active));
    try std.testing.expectError(error.InvalidLockId, gov.lockInfo(max_wake_locks));
}
