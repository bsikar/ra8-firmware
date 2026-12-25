//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported exported API for `fw_batt`. The policy itself is in
//! `internal/root.zig`; this file owns the exported symbols, the argument
//! guards in their original order, the `ra8_err_t` mapping, and the one
//! diagnostic line the C implementation emitted through `RA8_CHECK_NULL_PTR`.
//!
//! No HAL header is reachable from here. The library reads no hardware: a
//! caller hands it a percent and a charge flag, which is what keeps every
//! branch host-testable.

const std = @import("std");
const implementation = @import("internal/root.zig");

/// Nag state carried across calls (`fw_batt_monitor_t`).
pub const Monitor = implementation.Monitor;
/// Warning a single update raises (`fw_batt_nag_t`).
pub const Nag = implementation.Nag;

/// Subset of `ra8_err_t` this library returns.
pub const BattError = enum(u16) {
    ok = 0,
    null_ptr = 0x504,
};

/// Component tag on the library's log lines, matching the C's `s_tag`.
const tag: [*:0]const u8 = "fw_batt";

const ra8_log_emit_error = @import("fw_core").log.emitError;

/// Reset a nag monitor to the un-nagged, fully-armed state.
///
/// Mirrors `fw_batt_monitor_init`: one struct clear, no hardware access.
pub export fn fw_batt_monitor_init(mon: ?*Monitor) callconv(.c) u16 {
    const monitor = mon orelse {
        ra8_log_emit_error(tag, "mon must not be nullptr");
        return @backingInt(BattError.null_ptr);
    };
    monitor.reset();
    return @backingInt(BattError.ok);
}

/// Fold one SOC reading into the monitor and report the nag to raise.
///
/// Guard order is the contract: `mon` is rejected before `out_nag`, and both
/// before any band decision, so the host suite's null-guard case can tell the
/// two rejections apart by which call it made.
pub export fn fw_batt_update(
    mon: ?*Monitor,
    soc_pct: u8,
    charging: bool,
    out_nag: ?*Nag,
) callconv(.c) u16 {
    const monitor = mon orelse {
        ra8_log_emit_error(tag, "mon must not be nullptr");
        return @backingInt(BattError.null_ptr);
    };
    const out = out_nag orelse {
        ra8_log_emit_error(tag, "out_nag must not be nullptr");
        return @backingInt(BattError.null_ptr);
    };

    out.* = implementation.step(monitor, soc_pct, charging);
    return @backingInt(BattError.ok);
}

/// Map a nag level to a short, stable upper-case label.
///
/// The parameter is the raw enumerator byte: `fw_batt_nag_t` is
/// `uint8_t`-backed and the documented contract answers `"?"` for a value
/// outside the enum, which a Zig `Nag` parameter could not represent.
pub fn fw_batt_nag_str(nag: u8) callconv(.c) [*:0]const u8 {
    return implementation.label(nag);
}

comptime {
    // `ra8_err_t` is 16-bit across the repo; these two are the only codes the
    // library can return.
    std.debug.assert(@backingInt(BattError.ok) == 0);
    std.debug.assert(@backingInt(BattError.null_ptr) == 0x504);
    // The nag enumerators are public API: consumers switch on the numbers.
    std.debug.assert(@backingInt(Nag.none) == 0);
    std.debug.assert(@backingInt(Nag.low) == 1);
    std.debug.assert(@backingInt(Nag.critical) == 2);
    std.debug.assert(@sizeOf(Nag) == 1);
    std.debug.assert(@sizeOf(Monitor) == 2);
}

test "fw_batt_monitor_init and fw_batt_update reject null pointers" {
    try std.testing.expectEqual(@backingInt(BattError.null_ptr), fw_batt_monitor_init(null));
    var mon: Monitor = .{ .low_raised = false, .critical_raised = false };
    var nag: Nag = .none;
    try std.testing.expectEqual(@backingInt(BattError.null_ptr), fw_batt_update(null, 10, false, &nag));
    try std.testing.expectEqual(@backingInt(BattError.null_ptr), fw_batt_update(&mon, 10, false, null));
}

test "fw_batt_update enforces low/critical hysteresis and rearms when charging" {
    var mon: Monitor = .{ .low_raised = false, .critical_raised = false };
    try std.testing.expectEqual(@backingInt(BattError.ok), fw_batt_monitor_init(&mon));

    var nag: Nag = .none;
    try std.testing.expectEqual(@backingInt(BattError.ok), fw_batt_update(&mon, 50, false, &nag));
    try std.testing.expectEqual(Nag.none, nag);

    try std.testing.expectEqual(@backingInt(BattError.ok), fw_batt_update(&mon, 15, false, &nag));
    try std.testing.expectEqual(Nag.low, nag);
    try std.testing.expectEqual(@backingInt(BattError.ok), fw_batt_update(&mon, 15, false, &nag));
    try std.testing.expectEqual(Nag.none, nag);

    try std.testing.expectEqual(@backingInt(BattError.ok), fw_batt_update(&mon, 5, false, &nag));
    try std.testing.expectEqual(Nag.critical, nag);

    try std.testing.expectEqual(@backingInt(BattError.ok), fw_batt_update(&mon, 5, true, &nag));
    try std.testing.expectEqual(Nag.none, nag);
    try std.testing.expect(!mon.low_raised);
    try std.testing.expect(!mon.critical_raised);
}

test "fw_batt_nag_str returns stable labels for valid and out-of-range values" {
    try std.testing.expectEqualStrings("OK", std.mem.span(fw_batt_nag_str(@backingInt(Nag.none))));
    try std.testing.expectEqualStrings("LOW", std.mem.span(fw_batt_nag_str(@backingInt(Nag.low))));
    try std.testing.expectEqualStrings("CRITICAL", std.mem.span(fw_batt_nag_str(@backingInt(Nag.critical))));
    try std.testing.expectEqualStrings("?", std.mem.span(fw_batt_nag_str(99)));
}
