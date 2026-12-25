//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported exported API for `fw_power_profile`. The
//! accumulator core lives in `internal/root.zig`; this file owns the
//! module-static state the C implementation kept in `s_cfg` / `s_stats` /
//! `s_initialized`, the hook dispatch, the `ra8_err_t` mapping, and the
//! diagnostic log lines `RA8_CHECK_NULL_PTR` and `RA8_VALIDATE_INIT` emitted.

const builtin = @import("builtin");
const std = @import("std");
const implementation = @import("internal/root.zig");

/// Accumulator types of the published ABI.
const RegionStats = implementation.RegionStats;
/// Aggregate snapshot type of the published ABI.
pub const Stats = implementation.Stats;
/// Capacity of the accumulator array (`k_ra8_power_profile_max_regions`).
pub const max_regions = implementation.max_regions;

/// Subset of `ra8_err_t` this library returns.
pub const ProfileError = enum(u16) {
    ok = 0,
    invalid_state = 0x104,
    not_initialized = 0x10F,
    range_check_failed = 0x503,
    null_ptr = 0x504,
};

/// GPIO edge hook (`fw_power_profile_gpio_pulse_fn_t`).
pub const PulseFn = *const fn (ctx: ?*anyopaque, region_id: u8, entering: bool) callconv(.c) void;
/// Microsecond clock hook (`fw_power_profile_now_us_fn_t`).
pub const NowUsFn = *const fn (ctx: ?*anyopaque) callconv(.c) u64;

/// Initialisation configuration, laid out exactly as
/// `fw_power_profile_config_t`.
pub const Config = extern struct {
    pulse: ?PulseFn = null,
    now_us: ?NowUsFn = null,
    user_ctx_gpio: ?*anyopaque = null,
    user_ctx_time: ?*anyopaque = null,
};

/// Component tag for diagnostic logging, matching the C `RA8_POWER_PROFILE_TAG`.
const tag: [*:0]const u8 = "PWRPROF";

const ra8_log_emit_error = @import("fw_core").log.emitError;

var state: implementation.Profiler = .{};
var config: Config = .{};
var initialized: bool = false;

comptime {
    if (@sizeOf(ProfileError) != 2) @compileError("fw_power_profile error width");
    if (@backingInt(ProfileError.ok) != 0) @compileError("fw_power_profile success value");
    if (@backingInt(ProfileError.invalid_state) != 0x104) @compileError("fw_power_profile invalid-state value");
    if (@backingInt(ProfileError.not_initialized) != 0x10F) @compileError("fw_power_profile not-initialized value");
    if (@backingInt(ProfileError.range_check_failed) != 0x503) @compileError("fw_power_profile range-check value");
    if (@backingInt(ProfileError.null_ptr) != 0x504) @compileError("fw_power_profile null-pointer value");

    if (@sizeOf(RegionStats) != 40) @compileError("fw_power_profile_region_stats_t size");
    if (@alignOf(RegionStats) != 8) @compileError("fw_power_profile_region_stats_t alignment");
    if (@offsetOf(RegionStats, "entries") != 0) @compileError("region stats entries offset");
    if (@offsetOf(RegionStats, "exits") != 8) @compileError("region stats exits offset");
    if (@offsetOf(RegionStats, "total_time_us") != 16) @compileError("region stats total_time_us offset");
    if (@offsetOf(RegionStats, "last_enter_us") != 24) @compileError("region stats last_enter_us offset");
    if (@offsetOf(RegionStats, "is_open") != 32) @compileError("region stats is_open offset");

    if (@sizeOf(Stats) != 40 * 16) @compileError("fw_power_profile_stats_t size");
    if (max_regions != 16) @compileError("k_ra8_power_profile_max_regions");

    if (@offsetOf(Config, "pulse") != 0) @compileError("config pulse offset");
    if (@offsetOf(Config, "now_us") != @sizeOf(usize)) @compileError("config now_us offset");
    if (@offsetOf(Config, "user_ctx_gpio") != 2 * @sizeOf(usize)) @compileError("config user_ctx_gpio offset");
    if (@offsetOf(Config, "user_ctx_time") != 3 * @sizeOf(usize)) @compileError("config user_ctx_time offset");
    if (@sizeOf(Config) != 4 * @sizeOf(usize)) @compileError("fw_power_profile_config_t size");
}

/// Current timestamp, or 0 when no clock hook was configured.
fn nowUs() u64 {
    const hook = config.now_us orelse return 0;
    return hook(config.user_ctx_time);
}

/// Fire the GPIO hook when one was configured.
fn firePulse(region_id: u8, entering: bool) void {
    const hook = config.pulse orelse return;
    hook(config.user_ctx_gpio, region_id, entering);
}

/// Shared bounds check, so the out-of-range log line has one source.
fn validateRegion(region_id: u8) ProfileError {
    if (!implementation.Profiler.inRange(region_id)) {
        ra8_log_emit_error(tag, "region id out of range");
        return .range_check_failed;
    }
    return .ok;
}

/// Shared init guard, mirroring `RA8_VALIDATE_INIT`.
fn requireInitialized() ProfileError {
    if (!initialized) {
        ra8_log_emit_error(tag, "init not called");
        return .not_initialized;
    }
    return .ok;
}

/// `fw_power_profile_init`
pub export fn fw_power_profile_init(cfg: ?*const Config) callconv(.c) u16 {
    const source = cfg orelse {
        ra8_log_emit_error(tag, "cfg must not be nullptr");
        return @backingInt(ProfileError.null_ptr);
    };
    config = source.*;
    state.reset();
    initialized = true;
    return @backingInt(ProfileError.ok);
}

/// `fw_power_profile_mark_enter`
pub export fn fw_power_profile_mark_enter(region_id: u8) callconv(.c) u16 {
    const init_err = requireInitialized();
    if (init_err != .ok) return @backingInt(init_err);
    const range_err = validateRegion(region_id);
    if (range_err != .ok) return @backingInt(range_err);

    state.markEnter(region_id, nowUs());
    firePulse(region_id, true);
    return @backingInt(ProfileError.ok);
}

/// `fw_power_profile_mark_exit`
pub export fn fw_power_profile_mark_exit(region_id: u8) callconv(.c) u16 {
    const init_err = requireInitialized();
    if (init_err != .ok) return @backingInt(init_err);
    const range_err = validateRegion(region_id);
    if (range_err != .ok) return @backingInt(range_err);

    const outcome = state.markExit(region_id, nowUs());
    const result: ProfileError = switch (outcome) {
        .closed => .ok,
        .unmatched => blk: {
            ra8_log_emit_error(tag, "exit without matching enter");
            break :blk .invalid_state;
        },
    };

    firePulse(region_id, false);
    return @backingInt(result);
}

/// `fw_power_profile_get_stats`
pub export fn fw_power_profile_get_stats(out_stats: ?*Stats) callconv(.c) u16 {
    const init_err = requireInitialized();
    if (init_err != .ok) return @backingInt(init_err);
    const destination = out_stats orelse {
        ra8_log_emit_error(tag, "out_stats must not be nullptr");
        return @backingInt(ProfileError.null_ptr);
    };
    destination.* = state.stats;
    return @backingInt(ProfileError.ok);
}

/// `fw_power_profile_reset_stats`
pub export fn fw_power_profile_reset_stats() callconv(.c) u16 {
    const init_err = requireInitialized();
    if (init_err != .ok) return @backingInt(init_err);
    state.reset();
    return @backingInt(ProfileError.ok);
}

/// Test-only reset of the module-static state, so a Zig test can observe the
/// uninitialised branches the C tests reach by linking a fresh binary.
pub fn testOnlyTeardown() void {
    if (!builtin.is_test) @compileError("testOnlyTeardown is test-only");
    state.reset();
    config = .{};
    initialized = false;
}

test "fw_power_profile rejects calls before init and null cfg" {
    testOnlyTeardown();
    try std.testing.expectEqual(@backingInt(ProfileError.not_initialized), fw_power_profile_mark_enter(0));
    try std.testing.expectEqual(@backingInt(ProfileError.not_initialized), fw_power_profile_mark_exit(0));
    try std.testing.expectEqual(@backingInt(ProfileError.not_initialized), fw_power_profile_reset_stats());
    var stats: Stats = undefined;
    try std.testing.expectEqual(@backingInt(ProfileError.not_initialized), fw_power_profile_get_stats(&stats));
    try std.testing.expectEqual(@backingInt(ProfileError.null_ptr), fw_power_profile_init(null));
}

test "fw_power_profile enter and exit accumulate duration and fire pulses" {
    const Hooks = struct {
        var now: u64 = 0;
        var pulse_count: usize = 0;
        var last_region: u8 = 0xFF;
        var last_entering: bool = false;

        fn clock(_: ?*anyopaque) callconv(.c) u64 {
            return now;
        }
        fn pulse(_: ?*anyopaque, region_id: u8, entering: bool) callconv(.c) void {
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
    try std.testing.expectEqual(@backingInt(ProfileError.ok), fw_power_profile_init(&cfg));
    try std.testing.expectEqual(@backingInt(ProfileError.ok), fw_power_profile_mark_enter(3));
    try std.testing.expectEqual(@as(usize, 1), Hooks.pulse_count);
    try std.testing.expectEqual(@as(u8, 3), Hooks.last_region);
    try std.testing.expect(Hooks.last_entering);

    Hooks.now = 1_750;
    try std.testing.expectEqual(@backingInt(ProfileError.ok), fw_power_profile_mark_exit(3));
    try std.testing.expectEqual(@as(usize, 2), Hooks.pulse_count);
    try std.testing.expect(!Hooks.last_entering);

    var stats: Stats = undefined;
    try std.testing.expectEqual(@backingInt(ProfileError.ok), fw_power_profile_get_stats(&stats));
    try std.testing.expectEqual(@as(u64, 1), stats.regions[3].entries);
    try std.testing.expectEqual(@as(u64, 1), stats.regions[3].exits);
    try std.testing.expectEqual(@as(u64, 750), stats.regions[3].total_time_us);
    try std.testing.expect(!stats.regions[3].is_open);
}

test "fw_power_profile rejects out-of-range region, unmatched exit, and null stats" {
    testOnlyTeardown();
    defer testOnlyTeardown();
    const cfg: Config = .{};
    try std.testing.expectEqual(@backingInt(ProfileError.ok), fw_power_profile_init(&cfg));
    try std.testing.expectEqual(@backingInt(ProfileError.range_check_failed), fw_power_profile_mark_enter(max_regions));
    try std.testing.expectEqual(@backingInt(ProfileError.range_check_failed), fw_power_profile_mark_exit(max_regions));
    try std.testing.expectEqual(@backingInt(ProfileError.invalid_state), fw_power_profile_mark_exit(2));
    try std.testing.expectEqual(@backingInt(ProfileError.null_ptr), fw_power_profile_get_stats(null));
    try std.testing.expectEqual(@backingInt(ProfileError.ok), fw_power_profile_reset_stats());
}
