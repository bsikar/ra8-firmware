//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Watchdog-supervised app lifecycle controller (`RA8FW-1806`):
//! - Per-app heartbeat watchdog timeout monitoring
//! - Hardware/sandbox fault containment (MPU, stack overflow, bus/usage/hard
//!   fault, capability violation, watchdog starvation, panic trap)
//! - Structured zero-heap ARMv8-M crash report ring buffer
//! - Exponential restart backoff, crash-window quarantine, and healthy-run
//!   crash-streak reset with pending-confirm rollback hook
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");

/// Lifecycle state of a supervised app slot.
pub const LifecycleState = enum(u8) {
    empty = 0,
    stopped = 1,
    starting = 2,
    running = 3,
    backoff_wait = 4,
    quarantined = 5,
};

/// Cause of an app fault/containment event.
pub const FaultKind = enum(u8) {
    none = 0,
    watchdog_timeout = 1,
    mpu_mem_manage = 2,
    stack_overflow = 3,
    bus_fault = 4,
    usage_fault = 5,
    hard_fault = 6,
    cap_violation = 7,
    panic_trap = 8,
    oom_budget = 9,
    abi_trap = 10,
};

/// ARMv8-M fault register snapshot captured on hardware/sandbox trap.
pub const FaultContext = extern struct {
    pc: u32 = 0,
    lr: u32 = 0,
    sp: u32 = 0,
    psr: u32 = 0,
    cfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    psplim: u32 = 0,
    stack_used_bytes: u32 = 0,
    stack_limit_bytes: u32 = 0,
    detail_code: u32 = 0,
};

/// Fixed-size crash report persisted in the supervisor ring buffer.
pub const CrashReport = extern struct {
    timestamp_ms: u64 = 0,
    slot_id: u16 = 0,
    fault_kind: u8 = @backingInt(FaultKind.none),
    restart_attempt: u8 = 0,
    quarantined: u8 = 0,
    triggered_rollback: u8 = 0,
    _pad: [2]u8 = @splat(0),
    app_id: [32]u8 = @splat(0),
    ctx: FaultContext = .{},

    pub fn appIdSlice(self: *const CrashReport) []const u8 {
        return std.mem.sliceTo(&self.app_id, 0);
    }

    pub fn kind(self: *const CrashReport) FaultKind {
        return std.enums.fromInt(FaultKind, self.fault_kind) orelse .none;
    }
};

/// Restart backoff and quarantine policy.
pub const BackoffPolicy = struct {
    /// Delay before the first restart attempt (ms).
    initial_backoff_ms: u32 = 250,
    /// Upper bound on exponential backoff (ms).
    max_backoff_ms: u32 = 30_000,
    /// Number of crashes within `crash_window_ms` before quarantine.
    max_crashes_in_window: u8 = 3,
    /// Sliding window for counting repeated crashes (ms).
    crash_window_ms: u64 = 60_000,
    /// Continuous healthy runtime required to reset crash streak (ms).
    healthy_reset_ms: u64 = 30_000,
    /// If true, a `cap_violation` or `abi_trap` quarantines immediately.
    quarantine_on_security_fault: bool = false,
};

/// Registration parameters for a supervised app instance.
pub const AppConfig = struct {
    app_id: []const u8,
    heartbeat_timeout_ms: u32 = 2_000,
    pending_confirm: bool = false,
};

/// Action emitted by `tick` or `reportFault` so the runtime can execute hooks.
pub const SupervisorAction = enum(u8) {
    none = 0,
    contained_backoff = 1,
    contained_quarantined = 2,
    restart_ready = 3,
    confirmed_healthy = 4,
};

/// Result of a supervisor step for a specific slot.
pub const StepEvent = struct {
    slot_id: u16 = 0,
    action: SupervisorAction = .none,
    fault_kind: FaultKind = .none,
    should_rollback: bool = false,
};

/// Supervisor runtime hooks (optional; null when driven purely via returned events).
pub const Hooks = struct {
    ctx: ?*anyopaque = null,
    on_contain: ?*const fn (ctx: ?*anyopaque, slot_id: u16, app_id: []const u8, report: *const CrashReport) void = null,
    on_restart: ?*const fn (ctx: ?*anyopaque, slot_id: u16, app_id: []const u8) bool = null,
    on_rollback: ?*const fn (ctx: ?*anyopaque, app_id: []const u8) void = null,
    on_confirm: ?*const fn (ctx: ?*anyopaque, app_id: []const u8) void = null,
};

pub const SupervisorError = error{
    TableFull,
    UnknownSlot,
    DuplicateApp,
    InvalidAppId,
    InvalidTimeout,
    AppQuarantined,
    NotRunning,
};

/// Supervised slot state.
pub const SupervisedApp = struct {
    state: LifecycleState = .empty,
    app_id: [32]u8 = @splat(0),
    heartbeat_timeout_ms: u32 = 0,
    last_checkin_ms: u64 = 0,
    started_at_ms: u64 = 0,
    next_restart_ms: u64 = 0,
    window_start_ms: u64 = 0,
    crashes_in_window: u8 = 0,
    total_crashes: u32 = 0,
    total_restarts: u32 = 0,
    pending_confirm: bool = false,
    last_fault: FaultKind = .none,

    pub fn appIdSlice(self: *const SupervisedApp) []const u8 {
        return std.mem.sliceTo(&self.app_id, 0);
    }
};

/// Bounded crash-report ring buffer.
pub fn CrashLog(comptime capacity: usize) type {
    comptime {
        std.debug.assert(capacity > 0);
    }
    return struct {
        const Self = @This();

        reports: [capacity]CrashReport = @splat(.{}),
        write_idx: usize = 0,
        count: usize = 0,
        total_recorded: u64 = 0,

        pub fn push(self: *Self, rep: CrashReport) void {
            const idx = self.write_idx % capacity;
            self.reports[idx] = rep;
            self.write_idx = (idx + 1) % capacity;
            if (self.count < capacity) self.count += 1;
            self.total_recorded +|= 1;
        }

        pub fn latest(self: *const Self) ?CrashReport {
            if (self.count == 0) return null;
            const idx = if (self.write_idx == 0 or self.write_idx > capacity) capacity - 1 else self.write_idx - 1;
            return self.reports[idx];
        }
    };
}

/// Watchdog-supervised app lifecycle manager.
pub fn WatchdogSupervisor(comptime max_apps: usize, comptime crash_log_cap: usize) type {
    comptime {
        std.debug.assert(max_apps > 0 and max_apps <= std.math.maxInt(u16));
        std.debug.assert(crash_log_cap > 0);
    }
    return struct {
        const Self = @This();

        policy: BackoffPolicy = .{},
        hooks: Hooks = .{},
        slots: [max_apps]SupervisedApp = @splat(.{}),
        crash_log: CrashLog(crash_log_cap) = .{},

        pub fn init(policy: BackoffPolicy, hooks: Hooks) Self {
            return .{ .policy = policy, .hooks = hooks };
        }

        /// Register an app in `.stopped` state.
        pub fn register(self: *Self, cfg: AppConfig) SupervisorError!u16 {
            if (cfg.app_id.len == 0 or cfg.app_id.len >= 32) return SupervisorError.InvalidAppId;
            if (std.mem.indexOfScalar(u8, cfg.app_id, 0) != null) return SupervisorError.InvalidAppId;
            if (cfg.heartbeat_timeout_ms == 0) return SupervisorError.InvalidTimeout;

            var free_slot: ?usize = null;
            for (&self.slots, 0..) |*s, idx| {
                if (s.state != .empty) {
                    if (std.mem.eql(u8, s.appIdSlice(), cfg.app_id)) return SupervisorError.DuplicateApp;
                } else if (free_slot == null) {
                    free_slot = idx;
                }
            }
            const chosen = free_slot orelse return SupervisorError.TableFull;
            var entry: SupervisedApp = .{
                .state = .stopped,
                .heartbeat_timeout_ms = cfg.heartbeat_timeout_ms,
                .pending_confirm = cfg.pending_confirm,
            };
            @memcpy(entry.app_id[0..cfg.app_id.len], cfg.app_id);
            self.slots[chosen] = entry;
            return @intCast(chosen);
        }

        /// Remove an app from supervision.
        pub fn unregister(self: *Self, slot_id: u16) SupervisorError!void {
            const slot = try self.slotMut(slot_id);
            slot.* = .{};
        }

        /// Start (or restart) a supervised app at `now_ms`.
        pub fn start(self: *Self, slot_id: u16, now_ms: u64) SupervisorError!void {
            const slot = try self.slotMut(slot_id);
            if (slot.state == .quarantined) return SupervisorError.AppQuarantined;
            slot.state = .running;
            slot.started_at_ms = now_ms;
            slot.last_checkin_ms = now_ms;
        }

        /// Stop an app cleanly (not a fault).
        pub fn stop(self: *Self, slot_id: u16) SupervisorError!void {
            const slot = try self.slotMut(slot_id);
            slot.state = .stopped;
        }

        /// Clear quarantine so an operator or upgraded package can restart the slot.
        pub fn unquarantine(self: *Self, slot_id: u16) SupervisorError!void {
            const slot = try self.slotMut(slot_id);
            slot.state = .stopped;
            slot.crashes_in_window = 0;
            slot.window_start_ms = 0;
            slot.last_fault = .none;
        }

        /// Record a healthy heartbeat check-in from a running app.
        pub fn checkin(self: *Self, slot_id: u16, now_ms: u64) SupervisorError!void {
            const slot = try self.slotMut(slot_id);
            if (slot.state != .running) return SupervisorError.NotRunning;
            slot.last_checkin_ms = now_ms;
        }

        /// Report an immediate hardware or sandbox fault for `slot_id`.
        pub fn reportFault(
            self: *Self,
            slot_id: u16,
            kind: FaultKind,
            ctx: FaultContext,
            now_ms: u64,
        ) SupervisorError!StepEvent {
            const slot = try self.slotMut(slot_id);
            return self.containFault(slot_id, slot, kind, ctx, now_ms);
        }

        /// Advance supervisor timers: detect watchdog timeouts, confirm healthy runs,
        /// and execute backoff restarts when due. Writes emitted events into `out_events`.
        pub fn tick(self: *Self, now_ms: u64, out_events: []StepEvent) usize {
            var count: usize = 0;
            for (&self.slots, 0..) |*slot, idx| {
                const sid: u16 = @intCast(idx);
                switch (slot.state) {
                    .running => {
                        const elapsed_hb = now_ms -| slot.last_checkin_ms;
                        if (elapsed_hb > slot.heartbeat_timeout_ms) {
                            const ev = self.containFault(sid, slot, .watchdog_timeout, .{
                                .detail_code = @truncate(elapsed_hb),
                            }, now_ms);
                            if (count < out_events.len) {
                                out_events[count] = ev;
                                count += 1;
                            }
                            continue;
                        }

                        // Healthy-run streak reset and pending-confirm commit.
                        const uptime = now_ms -| slot.started_at_ms;
                        if (uptime >= self.policy.healthy_reset_ms) {
                            slot.crashes_in_window = 0;
                            if (slot.pending_confirm) {
                                slot.pending_confirm = false;
                                if (self.hooks.on_confirm) |cb| cb(self.hooks.ctx, slot.appIdSlice());
                                if (count < out_events.len) {
                                    out_events[count] = .{ .slot_id = sid, .action = .confirmed_healthy };
                                    count += 1;
                                }
                            }
                        }
                    },
                    .backoff_wait => {
                        if (now_ms >= slot.next_restart_ms) {
                            slot.total_restarts +|= 1;
                            var restarted = true;
                            if (self.hooks.on_restart) |cb| {
                                restarted = cb(self.hooks.ctx, sid, slot.appIdSlice());
                            }
                            if (restarted) {
                                slot.state = .running;
                                slot.started_at_ms = now_ms;
                                slot.last_checkin_ms = now_ms;
                            } else {
                                slot.state = .quarantined;
                            }
                            if (count < out_events.len) {
                                out_events[count] = .{
                                    .slot_id = sid,
                                    .action = if (restarted) .restart_ready else .contained_quarantined,
                                };
                                count += 1;
                            }
                        }
                    },
                    else => {},
                }
            }
            return count;
        }

        pub fn getSlot(self: *const Self, slot_id: u16) SupervisorError!*const SupervisedApp {
            if (slot_id >= max_apps or self.slots[slot_id].state == .empty) return SupervisorError.UnknownSlot;
            return &self.slots[slot_id];
        }

        /// Compute exponential backoff delay for crash attempt `attempt` (1-based).
        pub fn computeBackoffMs(self: *const Self, attempt: u8) u32 {
            const shift: u5 = @intCast(@min(attempt -| 1, 20));
            const raw = @as(u64, self.policy.initial_backoff_ms) << shift;
            return @intCast(@min(raw, @as(u64, self.policy.max_backoff_ms)));
        }

        fn slotMut(self: *Self, slot_id: u16) SupervisorError!*SupervisedApp {
            if (slot_id >= max_apps or self.slots[slot_id].state == .empty) return SupervisorError.UnknownSlot;
            return &self.slots[slot_id];
        }

        fn containFault(
            self: *Self,
            slot_id: u16,
            slot: *SupervisedApp,
            kind: FaultKind,
            ctx: FaultContext,
            now_ms: u64,
        ) StepEvent {
            // Sliding crash window accounting.
            if (slot.crashes_in_window == 0 or (now_ms -| slot.window_start_ms) > self.policy.crash_window_ms) {
                slot.window_start_ms = now_ms;
                slot.crashes_in_window = 1;
            } else {
                slot.crashes_in_window +|= 1;
            }
            slot.total_crashes +|= 1;
            slot.last_fault = kind;

            const is_sec_fault = (kind == .cap_violation or kind == .abi_trap);
            const quarantine = (slot.crashes_in_window >= self.policy.max_crashes_in_window) or
                (self.policy.quarantine_on_security_fault and is_sec_fault);

            const trigger_rollback = quarantine and slot.pending_confirm;
            if (quarantine) {
                slot.state = .quarantined;
                slot.next_restart_ms = 0;
            } else {
                const delay = self.computeBackoffMs(slot.crashes_in_window);
                slot.state = .backoff_wait;
                slot.next_restart_ms = now_ms +| delay;
            }

            const report: CrashReport = .{
                .timestamp_ms = now_ms,
                .slot_id = slot_id,
                .fault_kind = @backingInt(kind),
                .restart_attempt = slot.crashes_in_window,
                .quarantined = @intFromBool(quarantine),
                .triggered_rollback = @intFromBool(trigger_rollback),
                .app_id = slot.app_id,
                .ctx = ctx,
            };
            self.crash_log.push(report);

            if (self.hooks.on_contain) |cb| cb(self.hooks.ctx, slot_id, slot.appIdSlice(), &report);
            if (trigger_rollback) {
                slot.pending_confirm = false;
                if (self.hooks.on_rollback) |cb| cb(self.hooks.ctx, slot.appIdSlice());
            }

            return .{
                .slot_id = slot_id,
                .action = if (quarantine) .contained_quarantined else .contained_backoff,
                .fault_kind = kind,
                .should_rollback = trigger_rollback,
            };
        }
    };
}

test "watchdog timeout containment, exponential backoff, quarantine, and healthy isolation" {
    var sup = WatchdogSupervisor(4, 8).init(.{
        .initial_backoff_ms = 500,
        .max_backoff_ms = 4000,
        .max_crashes_in_window = 3,
        .crash_window_ms = 60_000,
        .healthy_reset_ms = 10_000,
    }, .{});

    const healthy = try sup.register(.{ .app_id = "com.ra8.healthy", .heartbeat_timeout_ms = 1000 });
    const hung = try sup.register(.{ .app_id = "com.ra8.hung", .heartbeat_timeout_ms = 1000, .pending_confirm = true });
    try sup.start(healthy, 0);
    try sup.start(hung, 0);

    var events: [8]StepEvent = undefined;

    // At t=500, healthy checks in; hung does not.
    try sup.checkin(healthy, 500);
    try std.testing.expectEqual(@as(usize, 0), sup.tick(500, &events));

    // At t=1100, hung exceeds 1000ms timeout -> contained + 500ms backoff (next=1600).
    try sup.checkin(healthy, 1100);
    const n1 = sup.tick(1100, &events);
    try std.testing.expectEqual(@as(usize, 1), n1);
    try std.testing.expectEqual(SupervisorAction.contained_backoff, events[0].action);
    try std.testing.expectEqual(FaultKind.watchdog_timeout, events[0].fault_kind);
    try std.testing.expectEqual(LifecycleState.running, (try sup.getSlot(healthy)).state);
    try std.testing.expectEqual(LifecycleState.backoff_wait, (try sup.getSlot(hung)).state);

    // At t=1600, hung restarts.
    try sup.checkin(healthy, 1600);
    const n2 = sup.tick(1600, &events);
    try std.testing.expectEqual(@as(usize, 1), n2);
    try std.testing.expectEqual(SupervisorAction.restart_ready, events[0].action);

    // Crash #2 via MPU fault -> 1000ms backoff (2x 500ms).
    const f2 = try sup.reportFault(hung, .mpu_mem_manage, .{
        .pc = 0x0200_1234,
        .cfsr = 0x0000_0082,
        .mmfar = 0x2000_0000,
    }, 1700);
    try std.testing.expectEqual(SupervisorAction.contained_backoff, f2.action);
    try std.testing.expectEqual(@as(u64, 2700), (try sup.getSlot(hung)).next_restart_ms);

    // Restart at t=2700, then crash #3 via stack overflow -> quarantined + rollback triggered!
    try sup.checkin(healthy, 2600);
    _ = sup.tick(2700, &events);
    const f3 = try sup.reportFault(hung, .stack_overflow, .{
        .sp = 0x2001_0000,
        .psplim = 0x2001_0100,
        .stack_used_bytes = 2304,
        .stack_limit_bytes = 2048,
    }, 2800);
    try std.testing.expectEqual(SupervisorAction.contained_quarantined, f3.action);
    try std.testing.expect(f3.should_rollback);
    try std.testing.expectEqual(LifecycleState.quarantined, (try sup.getSlot(hung)).state);
    try std.testing.expectError(SupervisorError.AppQuarantined, sup.start(hung, 3000));

    // Crash log captured all 3 structured reports.
    try std.testing.expectEqual(@as(usize, 3), sup.crash_log.count);
    const latest = sup.crash_log.latest() orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(FaultKind.stack_overflow, latest.kind());
    try std.testing.expectEqual(@as(u32, 0x2001_0100), latest.ctx.psplim);
    try std.testing.expectEqual(@as(u8, 1), latest.quarantined);
    try std.testing.expectEqual(@as(u8, 1), latest.triggered_rollback);

    // Healthy app never stopped running!
    try std.testing.expectEqual(LifecycleState.running, (try sup.getSlot(healthy)).state);
}

test "watchdog supervisor guards embedded NUL ids, invalid fault kinds, and u64 timestamp saturation" {
    var sup = WatchdogSupervisor(2, 2).init(.{
        .initial_backoff_ms = 500,
        .max_backoff_ms = 2000,
        .max_crashes_in_window = 3,
        .quarantine_on_security_fault = true,
    }, .{});

    try std.testing.expectError(SupervisorError.InvalidAppId, sup.register(.{ .app_id = "bad\x00id" }));
    try std.testing.expectError(SupervisorError.InvalidTimeout, sup.register(.{ .app_id = "ok", .heartbeat_timeout_ms = 0 }));

    const s0 = try sup.register(.{ .app_id = "com.ra8.a", .heartbeat_timeout_ms = 1000 });
    const s1 = try sup.register(.{ .app_id = "com.ra8.b", .heartbeat_timeout_ms = 1000 });
    try std.testing.expectError(SupervisorError.TableFull, sup.register(.{ .app_id = "com.ra8.c" }));

    try sup.start(s0, std.math.maxInt(u64) - 10);
    const ev = try sup.reportFault(s0, .bus_fault, .{}, std.math.maxInt(u64) - 10);
    try std.testing.expectEqual(SupervisorAction.contained_backoff, ev.action);
    try std.testing.expectEqual(std.math.maxInt(u64), (try sup.getSlot(s0)).next_restart_ms);

    // Immediate quarantine on security fault + recovery via unquarantine.
    try sup.start(s1, 0);
    const sec_ev = try sup.reportFault(s1, .cap_violation, .{}, 100);
    try std.testing.expectEqual(SupervisorAction.contained_quarantined, sec_ev.action);
    try sup.unquarantine(s1);
    try sup.start(s1, 200);
    try std.testing.expectEqual(LifecycleState.running, (try sup.getSlot(s1)).state);

    // Corrupted raw fault_kind byte decodes safely to .none instead of trapping.
    const corrupted = CrashReport{ .fault_kind = 0xFE };
    try std.testing.expectEqual(FaultKind.none, corrupted.kind());
}
