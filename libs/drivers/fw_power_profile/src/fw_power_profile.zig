//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig API for `fw_power_profile`. The accumulator core lives in
//! `internal/root.zig`; this file owns the module state, hook dispatch,
//! error mapping, and optional diagnostic log hook.

const builtin = @import("builtin");
const std = @import("std");
const implementation = @import("internal/root.zig");
const fw_core = @import("fw_core");

/// Pure region profiler state machine.
pub const Profiler = implementation.Profiler;
/// Per-region accumulator snapshot.
pub const RegionStats = implementation.RegionStats;
/// Aggregate snapshot across all profiler regions.
pub const Stats = implementation.Stats;
/// Capacity of the accumulator array.
pub const max_regions = implementation.max_regions;

/// Subset of firmware error codes this library returns.
pub const ProfileError = enum(u16) {
    ok = 0,
    invalid_state = 0x104,
    not_initialized = 0x10F,
    range_check_failed = 0x503,
    null_ptr = 0x504,
};

/// GPIO edge hook invoked on region transitions.
pub const PulseFn = *const fn (ctx: ?*anyopaque, region_id: u8, entering: bool) void;
/// Microsecond clock hook used to timestamp region intervals.
pub const NowUsFn = *const fn (ctx: ?*anyopaque) u64;
/// Optional diagnostic error sink.
pub const LogErrorFn = *const fn (tag: [:0]const u8, message: [:0]const u8) void;

/// Initialization configuration for the module-global profiler instance.
pub const Config = struct {
    pulse: ?PulseFn = null,
    now_us: ?NowUsFn = null,
    user_ctx_gpio: ?*anyopaque = null,
    user_ctx_time: ?*anyopaque = null,
};

const tag = "PWRPROF";

var state: implementation.Profiler = .{};
var config: Config = .{};
var initialized: bool = false;
var log_error_hook: ?LogErrorFn = if (builtin.is_test) null else defaultLogError;

fn defaultLogError(log_tag: [:0]const u8, message: [:0]const u8) void {
    fw_core.log.emitError(log_tag.ptr, message.ptr);
}

fn emitError(message: [:0]const u8) void {
    if (log_error_hook) |hook| hook(tag, message);
}

/// Override the error log sink (pass `null` to silence).
pub fn setLogErrorHook(hook: ?LogErrorFn) void {
    log_error_hook = hook;
}

comptime {
    if (@sizeOf(ProfileError) != 2) @compileError("fw_power_profile error width");
    if (@backingInt(ProfileError.ok) != 0) @compileError("fw_power_profile success value");
    if (@backingInt(ProfileError.invalid_state) != 0x104) @compileError("fw_power_profile invalid-state value");
    if (@backingInt(ProfileError.not_initialized) != 0x10F) @compileError("fw_power_profile not-initialized value");
    if (@backingInt(ProfileError.range_check_failed) != 0x503) @compileError("fw_power_profile range-check value");
    if (@backingInt(ProfileError.null_ptr) != 0x504) @compileError("fw_power_profile null-pointer value");
    if (max_regions != 16) @compileError("power profile max_regions");
}

fn nowUs() u64 {
    const hook = config.now_us orelse return 0;
    return hook(config.user_ctx_time);
}

fn firePulse(region_id: u8, entering: bool) void {
    const hook = config.pulse orelse return;
    hook(config.user_ctx_gpio, region_id, entering);
}

fn validateRegion(region_id: u8) ProfileError {
    if (!implementation.Profiler.inRange(region_id)) {
        emitError("region id out of range");
        return .range_check_failed;
    }
    return .ok;
}

fn requireInitialized() ProfileError {
    if (!initialized) {
        emitError("init not called");
        return .not_initialized;
    }
    return .ok;
}

pub fn init(cfg: ?*const Config) u16 {
    const source = cfg orelse {
        emitError("cfg must not be nullptr");
        return @backingInt(ProfileError.null_ptr);
    };
    config = source.*;
    state.reset();
    initialized = true;
    return @backingInt(ProfileError.ok);
}

pub fn markEnter(region_id: u8) u16 {
    const init_err = requireInitialized();
    if (init_err != .ok) return @backingInt(init_err);
    const range_err = validateRegion(region_id);
    if (range_err != .ok) return @backingInt(range_err);

    state.markEnter(region_id, nowUs());
    firePulse(region_id, true);
    return @backingInt(ProfileError.ok);
}

pub fn markExit(region_id: u8) u16 {
    const init_err = requireInitialized();
    if (init_err != .ok) return @backingInt(init_err);
    const range_err = validateRegion(region_id);
    if (range_err != .ok) return @backingInt(range_err);

    const outcome = state.markExit(region_id, nowUs());
    const result: ProfileError = switch (outcome) {
        .closed => .ok,
        .unmatched => blk: {
            emitError("exit without matching enter");
            break :blk .invalid_state;
        },
    };

    firePulse(region_id, false);
    return @backingInt(result);
}

pub fn getStats(out_stats: ?*Stats) u16 {
    const init_err = requireInitialized();
    if (init_err != .ok) return @backingInt(init_err);
    const destination = out_stats orelse {
        emitError("out_stats must not be nullptr");
        return @backingInt(ProfileError.null_ptr);
    };
    destination.* = state.stats;
    return @backingInt(ProfileError.ok);
}

pub fn resetStats() u16 {
    const init_err = requireInitialized();
    if (init_err != .ok) return @backingInt(init_err);
    state.reset();
    return @backingInt(ProfileError.ok);
}

/// Test-only reset of the module state.
pub fn testOnlyTeardown() void {
    if (!builtin.is_test) @compileError("testOnlyTeardown is test-only");
    state.reset();
    config = .{};
    initialized = false;
}

test "fw_power_profile rejects calls before init and null cfg" {
    testOnlyTeardown();
    try std.testing.expectEqual(@backingInt(ProfileError.not_initialized), markEnter(0));
    try std.testing.expectEqual(@backingInt(ProfileError.not_initialized), markExit(0));
    try std.testing.expectEqual(@backingInt(ProfileError.not_initialized), resetStats());
    var stats: Stats = .{};
    try std.testing.expectEqual(@backingInt(ProfileError.not_initialized), getStats(&stats));
    try std.testing.expectEqual(@backingInt(ProfileError.null_ptr), init(null));
}

test "fw_power_profile enter and exit accumulate duration and fire pulses" {
    const Hooks = struct {
        var now: u64 = 0;
        var pulse_count: usize = 0;
        var last_region: u8 = 0xFF;
        var last_entering: bool = false;

        fn clock(_: ?*anyopaque) u64 {
            return now;
        }
        fn pulse(_: ?*anyopaque, region_id: u8, entering: bool) void {
            pulse_count += 1;
            last_region = region_id;
            last_entering = entering;
        }
    };
    testOnlyTeardown();
    defer testOnlyTeardown();
    Hooks.now = 1_000;
    Hooks.pulse_count = 0;
    const cfg: Config = .{ .pulse = Hooks.pulse, .now_us = Hooks.clock };
    try std.testing.expectEqual(@backingInt(ProfileError.ok), init(&cfg));
    try std.testing.expectEqual(@backingInt(ProfileError.ok), markEnter(3));
    try std.testing.expectEqual(@as(usize, 1), Hooks.pulse_count);
    try std.testing.expectEqual(@as(u8, 3), Hooks.last_region);
    try std.testing.expect(Hooks.last_entering);

    Hooks.now = 1_750;
    try std.testing.expectEqual(@backingInt(ProfileError.ok), markExit(3));
    try std.testing.expectEqual(@as(usize, 2), Hooks.pulse_count);
    try std.testing.expect(!Hooks.last_entering);

    var stats: Stats = .{};
    try std.testing.expectEqual(@backingInt(ProfileError.ok), getStats(&stats));
    try std.testing.expectEqual(@as(u64, 1), stats.regions[3].entries);
    try std.testing.expectEqual(@as(u64, 1), stats.regions[3].exits);
    try std.testing.expectEqual(@as(u64, 750), stats.regions[3].total_time_us);
    try std.testing.expect(!stats.regions[3].is_open);
}

test "fw_power_profile rejects out-of-range region, unmatched exit, and null stats" {
    testOnlyTeardown();
    defer testOnlyTeardown();
    const cfg: Config = .{};
    try std.testing.expectEqual(@backingInt(ProfileError.ok), init(&cfg));
    try std.testing.expectEqual(@backingInt(ProfileError.range_check_failed), markEnter(max_regions));
    try std.testing.expectEqual(@backingInt(ProfileError.range_check_failed), markExit(max_regions));
    try std.testing.expectEqual(@backingInt(ProfileError.invalid_state), markExit(2));
    try std.testing.expectEqual(@backingInt(ProfileError.null_ptr), getStats(null));
    try std.testing.expectEqual(@backingInt(ProfileError.ok), resetStats());
}

const abi = @This();

const ok = @backingInt(abi.ProfileError.ok);
const invalid_state = @backingInt(abi.ProfileError.invalid_state);
const not_initialized = @backingInt(abi.ProfileError.not_initialized);
const range_check_failed = @backingInt(abi.ProfileError.range_check_failed);
const null_ptr = @backingInt(abi.ProfileError.null_ptr);

/// Mock GPIO log, standing in for the C suite's `s_gpio`.
const PulseLog = struct {
    var count: usize = 0;
    var regions: [8]u8 = @splat(0);
    var entering: [8]bool = @splat(false);
    var last_ctx: ?*anyopaque = null;
    var ctx_token: u8 = 0x5A;

    fn clear() void {
        count = 0;
        last_ctx = null;
    }

    fn record(ctx: ?*anyopaque, region_id: u8, is_entering: bool) void {
        last_ctx = ctx;
        if (count < regions.len) {
            regions[count] = region_id;
            entering[count] = is_entering;
        }
        count += 1;
    }
};

/// Mock clock, standing in for the C suite's injected RTC.
const Clock = struct {
    var value: u64 = 0;
    var last_ctx: ?*anyopaque = null;
    var ctx_token: u8 = 0xA5;

    fn clear() void {
        value = 0;
        last_ctx = null;
    }

    fn read(ctx: ?*anyopaque) u64 {
        last_ctx = ctx;
        return value;
    }
};

fn initWithMocks() void {
    PulseLog.clear();
    Clock.clear();
    var cfg: abi.Config = .{
        .pulse = PulseLog.record,
        .now_us = Clock.read,
        .user_ctx_gpio = &PulseLog.ctx_token,
        .user_ctx_time = &Clock.ctx_token,
    };
    std.debug.assert(abi.init(&cfg) == ok);
}

test "init rejects a null config" {
    abi.testOnlyTeardown();
    try std.testing.expectEqual(null_ptr, abi.init(null));
}

test "every entry point rejects calls before init" {
    abi.testOnlyTeardown();
    var stats: abi.Stats = .{};
    try std.testing.expectEqual(not_initialized, abi.markEnter(0));
    try std.testing.expectEqual(not_initialized, abi.markExit(0));
    try std.testing.expectEqual(not_initialized, abi.getStats(&stats));
    try std.testing.expectEqual(not_initialized, abi.resetStats());
}

test "init zeroes every accumulator" {
    abi.testOnlyTeardown();
    initWithMocks();

    var stats: abi.Stats = .{};
    try std.testing.expectEqual(ok, abi.getStats(&stats));
    for (stats.regions) |slot| {
        try std.testing.expectEqual(@as(u64, 0), slot.entries);
        try std.testing.expectEqual(@as(u64, 0), slot.exits);
        try std.testing.expectEqual(@as(u64, 0), slot.total_time_us);
        try std.testing.expect(!slot.is_open);
    }
}

test "enter and exit pulse the gpio hook once each, in order" {
    abi.testOnlyTeardown();
    initWithMocks();

    try std.testing.expectEqual(ok, abi.markEnter(0));
    try std.testing.expectEqual(ok, abi.markExit(0));

    try std.testing.expectEqual(@as(usize, 2), PulseLog.count);
    try std.testing.expectEqual(@as(u8, 0), PulseLog.regions[0]);
    try std.testing.expect(PulseLog.entering[0]);
    try std.testing.expectEqual(@as(u8, 0), PulseLog.regions[1]);
    try std.testing.expect(!PulseLog.entering[1]);
}

test "time accumulates across pairs through the clock hook" {
    abi.testOnlyTeardown();
    initWithMocks();

    Clock.value = 100;
    try std.testing.expectEqual(ok, abi.markEnter(1));
    Clock.value = 250;
    try std.testing.expectEqual(ok, abi.markExit(1));
    Clock.value = 1_000;
    try std.testing.expectEqual(ok, abi.markEnter(1));
    Clock.value = 1_200;
    try std.testing.expectEqual(ok, abi.markExit(1));

    var stats: abi.Stats = .{};
    try std.testing.expectEqual(ok, abi.getStats(&stats));
    try std.testing.expectEqual(@as(u64, 2), stats.regions[1].entries);
    try std.testing.expectEqual(@as(u64, 2), stats.regions[1].exits);
    try std.testing.expectEqual(@as(u64, 350), stats.regions[1].total_time_us);
    try std.testing.expect(!stats.regions[1].is_open);
}

test "exit without enter reports invalid state and still pulses" {
    abi.testOnlyTeardown();
    initWithMocks();

    try std.testing.expectEqual(invalid_state, abi.markExit(4));
    try std.testing.expectEqual(@as(usize, 1), PulseLog.count);
    try std.testing.expect(!PulseLog.entering[0]);

    var stats: abi.Stats = .{};
    try std.testing.expectEqual(ok, abi.getStats(&stats));
    try std.testing.expectEqual(@as(u64, 0), stats.regions[4].entries);
    try std.testing.expectEqual(@as(u64, 1), stats.regions[4].exits);
}

test "out-of-range region ids are rejected on both edges" {
    abi.testOnlyTeardown();
    initWithMocks();

    try std.testing.expectEqual(range_check_failed, abi.markEnter(abi.max_regions));
    try std.testing.expectEqual(range_check_failed, abi.markExit(255));
    try std.testing.expectEqual(@as(usize, 0), PulseLog.count);
}

test "get_stats rejects a null destination" {
    abi.testOnlyTeardown();
    initWithMocks();
    try std.testing.expectEqual(null_ptr, abi.getStats(null));
}

test "reset_stats clears accumulators and keeps the hooks" {
    abi.testOnlyTeardown();
    initWithMocks();

    Clock.value = 10;
    try std.testing.expectEqual(ok, abi.markEnter(2));
    Clock.value = 60;
    try std.testing.expectEqual(ok, abi.markExit(2));
    try std.testing.expectEqual(ok, abi.resetStats());

    var stats: abi.Stats = .{};
    try std.testing.expectEqual(ok, abi.getStats(&stats));
    for (stats.regions) |slot| {
        try std.testing.expectEqual(@as(u64, 0), slot.entries);
        try std.testing.expectEqual(@as(u64, 0), slot.exits);
        try std.testing.expectEqual(@as(u64, 0), slot.total_time_us);
        try std.testing.expect(!slot.is_open);
    }

    PulseLog.clear();
    try std.testing.expectEqual(ok, abi.markEnter(2));
    try std.testing.expectEqual(@as(usize, 1), PulseLog.count);
    try std.testing.expectEqual(@as(?*anyopaque, &PulseLog.ctx_token), PulseLog.last_ctx);
    try std.testing.expectEqual(@as(?*anyopaque, &Clock.ctx_token), Clock.last_ctx);
}

test "null hooks leave the profiler a pure software accumulator" {
    abi.testOnlyTeardown();
    var cfg: abi.Config = .{};
    try std.testing.expectEqual(ok, abi.init(&cfg));

    try std.testing.expectEqual(ok, abi.markEnter(3));
    try std.testing.expectEqual(ok, abi.markExit(3));

    var stats: abi.Stats = .{};
    try std.testing.expectEqual(ok, abi.getStats(&stats));
    try std.testing.expectEqual(@as(u64, 1), stats.regions[3].entries);
    try std.testing.expectEqual(@as(u64, 1), stats.regions[3].exits);
    try std.testing.expectEqual(@as(u64, 0), stats.regions[3].total_time_us);
}

test "regions stay independent across the ABI" {
    abi.testOnlyTeardown();
    initWithMocks();

    Clock.value = 100;
    try std.testing.expectEqual(ok, abi.markEnter(0));
    Clock.value = 200;
    try std.testing.expectEqual(ok, abi.markEnter(5));
    Clock.value = 350;
    try std.testing.expectEqual(ok, abi.markExit(5));
    Clock.value = 500;
    try std.testing.expectEqual(ok, abi.markExit(0));

    var stats: abi.Stats = .{};
    try std.testing.expectEqual(ok, abi.getStats(&stats));
    try std.testing.expectEqual(@as(u64, 400), stats.regions[0].total_time_us);
    try std.testing.expectEqual(@as(u64, 150), stats.regions[5].total_time_us);
    try std.testing.expect(!stats.regions[0].is_open);
    try std.testing.expect(!stats.regions[5].is_open);
}
