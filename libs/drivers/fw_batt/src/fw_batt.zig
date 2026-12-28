//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig API for `fw_batt`. The hysteresis policy itself lives in
//! `internal/root.zig`; this file owns the argument guards, error mapping,
//! and optional diagnostic log hook.
//!
//! No HAL module is reachable from here. The library reads no hardware: a
//! caller hands it a percent and a charge flag, keeping every branch
//! host-testable.

const builtin = @import("builtin");
const std = @import("std");
const implementation = @import("internal/root.zig");
const fw_core = @import("fw_core");

/// Nag state carried across calls.
pub const Monitor = implementation.Monitor;
/// Warning a single update raises.
pub const Nag = implementation.Nag;
/// Pure state transition step.
pub const step = implementation.step;
/// Stable upper-case label lookup.
pub const label = implementation.label;

/// Subset of firmware error codes this library returns.
pub const BattError = enum(u16) {
    ok = 0,
    null_ptr = 0x504,
};

/// Optional diagnostic error sink (defaults to `fw_core.log.emitError` outside tests).
pub const LogErrorFn = *const fn (tag: [:0]const u8, message: [:0]const u8) void;

const tag = "fw_batt";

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

/// Reset a nag monitor to the un-nagged, fully-armed state.
pub fn monitorInit(mon: ?*Monitor) u16 {
    const monitor = mon orelse {
        emitError("mon must not be nullptr");
        return @backingInt(BattError.null_ptr);
    };
    monitor.reset();
    return @backingInt(BattError.ok);
}

/// Fold one SOC reading into the monitor and report the nag to raise.
pub fn update(
    mon: ?*Monitor,
    soc_pct: u8,
    charging: bool,
    out_nag: ?*Nag,
) u16 {
    const monitor = mon orelse {
        emitError("mon must not be nullptr");
        return @backingInt(BattError.null_ptr);
    };
    const out = out_nag orelse {
        emitError("out_nag must not be nullptr");
        return @backingInt(BattError.null_ptr);
    };

    out.* = implementation.step(monitor, soc_pct, charging);
    return @backingInt(BattError.ok);
}

/// Map a nag level to a short, stable upper-case label.
pub fn nagStr(nag: u8) [:0]const u8 {
    return implementation.label(nag);
}

comptime {
    std.debug.assert(@backingInt(BattError.ok) == 0);
    std.debug.assert(@backingInt(BattError.null_ptr) == 0x504);
    std.debug.assert(@backingInt(Nag.none) == 0);
    std.debug.assert(@backingInt(Nag.low) == 1);
    std.debug.assert(@backingInt(Nag.critical) == 2);
    std.debug.assert(@sizeOf(Nag) == 1);
    std.debug.assert(@sizeOf(Monitor) == 2);
}

test "monitorInit and update reject null pointers" {
    setLogErrorHook(null);
    try std.testing.expectEqual(@backingInt(BattError.null_ptr), monitorInit(null));
    var mon: Monitor = .{ .low_raised = false, .critical_raised = false };
    var nag: Nag = .none;
    try std.testing.expectEqual(@backingInt(BattError.null_ptr), update(null, 10, false, &nag));
    try std.testing.expectEqual(@backingInt(BattError.null_ptr), update(&mon, 10, false, null));
}

test "update enforces low/critical hysteresis and rearms when charging" {
    setLogErrorHook(null);
    var mon: Monitor = .{ .low_raised = false, .critical_raised = false };
    try std.testing.expectEqual(@backingInt(BattError.ok), monitorInit(&mon));

    var nag: Nag = .none;
    try std.testing.expectEqual(@backingInt(BattError.ok), update(&mon, 50, false, &nag));
    try std.testing.expectEqual(Nag.none, nag);

    try std.testing.expectEqual(@backingInt(BattError.ok), update(&mon, 15, false, &nag));
    try std.testing.expectEqual(Nag.low, nag);
    try std.testing.expectEqual(@backingInt(BattError.ok), update(&mon, 15, false, &nag));
    try std.testing.expectEqual(Nag.none, nag);

    try std.testing.expectEqual(@backingInt(BattError.ok), update(&mon, 5, false, &nag));
    try std.testing.expectEqual(Nag.critical, nag);

    try std.testing.expectEqual(@backingInt(BattError.ok), update(&mon, 5, true, &nag));
    try std.testing.expectEqual(Nag.none, nag);
    try std.testing.expect(!mon.low_raised);
    try std.testing.expect(!mon.critical_raised);
}

test "nagStr returns stable strings for known and unknown values" {
    try std.testing.expectEqualStrings("OK", nagStr(@backingInt(Nag.none)));
    try std.testing.expectEqualStrings("LOW", nagStr(@backingInt(Nag.low)));
    try std.testing.expectEqualStrings("CRITICAL", nagStr(@backingInt(Nag.critical)));
    try std.testing.expectEqualStrings("?", nagStr(99));
}
