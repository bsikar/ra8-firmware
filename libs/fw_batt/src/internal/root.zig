//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure low-battery nag policy: the edge-triggered band detector with
//! hysteresis that `libs/fw_batt/inc/fw_batt.h` documents, with no C ABI
//! and no logging in sight. A caller folds one state-of-charge reading in
//! per tick and gets back the warning to surface, if any.
//!
//! The step is a single forward pass: no loop, no recursion, no allocation
//! (NASA P10 rules 1-3), so it behaves identically on the host harness and
//! on the RA8D2.

const std = @import("std");

/// Low-battery threshold, inclusive (`k_ra8_batt_low_pct`).
const low_pct: u8 = 20;
/// Critical threshold, inclusive (`k_ra8_batt_critical_pct`).
const critical_pct: u8 = 10;
/// Hysteresis above a band needed to re-arm it (`k_ra8_batt_rearm_margin`).
const rearm_margin: u8 = 3;
/// State-of-charge clamp ceiling (`k_ra8_batt_pct_max`).
const pct_max: u8 = 100;

/// SOC must rise strictly above this for the low band to re-arm.
const low_rearm_pct: u8 = low_pct + rearm_margin;
/// SOC must rise strictly above this for the critical band to re-arm.
const critical_rearm_pct: u8 = critical_pct + rearm_margin;

/// Warning a single step raises (`fw_batt_nag_t`).
pub const Nag = enum(u8) {
    none = 0,
    low = 1,
    critical = 2,
};

/// Caller-owned nag state carried across steps (`fw_batt_monitor_t`).
///
/// A flag is true only between its band's nag and its re-arm.
pub const Monitor = extern struct {
    low_raised: bool,
    critical_raised: bool,

    /// Reset to the un-nagged, fully-armed state.
    pub fn reset(self: *Monitor) void {
        self.low_raised = false;
        self.critical_raised = false;
    }
};

/// Clamp a reported percent into `0..=pct_max`.
///
/// The C did this with a ternary, so an over-range reading reads as full
/// rather than being rejected.
fn clampSoc(soc_pct: u8) u8 {
    return if (soc_pct > pct_max) pct_max else soc_pct;
}

/// Whether a band re-arms this step: charging, or SOC recovered strictly
/// past the band's margin.
///
/// This is the `charging || (soc > rearm)` decision the MC/DC vectors in
/// `tests/misc/src/test_ra8_batt.c` pin, kept as one named predicate so both
/// bands share exactly one implementation.
fn rearms(charging: bool, soc: u8, rearm_above_pct: u8) bool {
    return charging or (soc > rearm_above_pct);
}

/// Whether a band fires this step: inside the band and not already raised.
pub fn raises(soc: u8, threshold_pct: u8, already_raised: bool) bool {
    return (soc <= threshold_pct) and !already_raised;
}

/// Fold one reading into `mon` and report the warning to surface.
///
/// Re-arm runs first (so a recovery in the same step that dips back can
/// warn again), then, only while not charging, the two bands raise. A drop
/// that enters both bands at once reports the worse of the two, which is
/// why the critical arm is checked second and overwrites.
pub fn step(mon: *Monitor, soc_pct: u8, charging: bool) Nag {
    const soc = clampSoc(soc_pct);

    if (rearms(charging, soc, low_rearm_pct)) {
        mon.low_raised = false;
    }
    if (rearms(charging, soc, critical_rearm_pct)) {
        mon.critical_raised = false;
    }

    var nag: Nag = .none;
    if (!charging) {
        if (raises(soc, low_pct, mon.low_raised)) {
            mon.low_raised = true;
            nag = .low;
        }
        if (raises(soc, critical_pct, mon.critical_raised)) {
            mon.critical_raised = true;
            nag = .critical;
        }
    }
    return nag;
}

/// Short, stable upper-case label for a nag value.
///
/// Takes the raw byte rather than `Nag`, because the C contract documents a
/// `"?"` answer for an out-of-range enumerator and the host suite passes
/// 200 to check it.
pub fn label(nag: u8) [*:0]const u8 {
    return switch (nag) {
        @backingInt(Nag.none) => "OK",
        @backingInt(Nag.low) => "LOW",
        @backingInt(Nag.critical) => "CRITICAL",
        else => "?",
    };
}

comptime {
    // The monitor is two packed booleans in the C, and consumers embed it by
    // value, so its shape is part of the ABI.
    std.debug.assert(@sizeOf(Monitor) == 2);
    std.debug.assert(@offsetOf(Monitor, "low_raised") == 0);
    std.debug.assert(@offsetOf(Monitor, "critical_raised") == 1);
    // Thresholds are a public enum in the header; a drift here is a contract
    // break, not an implementation detail.
    std.debug.assert(low_rearm_pct == 23);
    std.debug.assert(critical_rearm_pct == 13);
}

// --- tests ---

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const implementation = @import("root.zig");

    fn freshMonitor() Monitor {
        var mon: Monitor = .{ .low_raised = true, .critical_raised = true };
        mon.reset();
        return mon;
    }

    test "reset arms both bands" {
        var mon: Monitor = .{ .low_raised = true, .critical_raised = true };
        mon.reset();
        try std.testing.expect(!mon.low_raised);
        try std.testing.expect(!mon.critical_raised);
    }

    test "thresholds match the published header values" {
        try std.testing.expectEqual(@as(u8, 20), low_pct);
        try std.testing.expectEqual(@as(u8, 10), critical_pct);
        try std.testing.expectEqual(@as(u8, 3), rearm_margin);
        try std.testing.expectEqual(@as(u8, 100), pct_max);
        try std.testing.expectEqual(@as(u8, 23), low_rearm_pct);
        try std.testing.expectEqual(@as(u8, 13), critical_rearm_pct);
    }

    test "clampSoc caps at the ceiling and passes everything below through" {
        try std.testing.expectEqual(@as(u8, 0), clampSoc(0));
        try std.testing.expectEqual(@as(u8, 55), clampSoc(55));
        try std.testing.expectEqual(@as(u8, 100), clampSoc(100));
        try std.testing.expectEqual(@as(u8, 100), clampSoc(101));
        try std.testing.expectEqual(@as(u8, 100), clampSoc(200));
        try std.testing.expectEqual(@as(u8, 100), clampSoc(255));
    }

    test "rearms is true on charging regardless of SOC" {
        try std.testing.expect(rearms(true, 0, low_rearm_pct));
        try std.testing.expect(rearms(true, 100, low_rearm_pct));
    }

    test "rearms needs SOC strictly above the margin when not charging" {
        try std.testing.expect(!rearms(false, 23, low_rearm_pct));
        try std.testing.expect(rearms(false, 24, low_rearm_pct));
        try std.testing.expect(!rearms(false, 13, critical_rearm_pct));
        try std.testing.expect(rearms(false, 14, critical_rearm_pct));
    }

    test "raises is inclusive at the threshold and false once already raised" {
        try std.testing.expect(implementation.raises(20, low_pct, false));
        try std.testing.expect(!implementation.raises(21, low_pct, false));
        try std.testing.expect(!implementation.raises(20, low_pct, true));
        try std.testing.expect(implementation.raises(10, critical_pct, false));
        try std.testing.expect(!implementation.raises(11, critical_pct, false));
    }

    test "healthy reading is quiet" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 72, false));
        try std.testing.expect(!mon.low_raised);
    }

    test "low band fires once on the descent and stays quiet below" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.low, implementation.step(&mon, 20, false));
        try std.testing.expect(mon.low_raised);
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 18, false));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 15, false));
    }

    test "critical band fires once on the descent and stays quiet below" {
        var mon = freshMonitor();
        _ = implementation.step(&mon, 20, false);
        try std.testing.expectEqual(Nag.critical, implementation.step(&mon, 10, false));
        try std.testing.expect(mon.critical_raised);
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 8, false));
    }

    test "a drop straight into both bands reports the worse one" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.critical, implementation.step(&mon, 4, false));
        try std.testing.expect(mon.low_raised);
        try std.testing.expect(mon.critical_raised);
    }

    test "empty battery from fresh raises critical" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.critical, implementation.step(&mon, 0, false));
    }

    test "an over-range reading clamps to full and is quiet" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 200, false));
        try std.testing.expect(!mon.low_raised);
        try std.testing.expect(!mon.critical_raised);
    }

    test "low re-arms only past its margin" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.low, implementation.step(&mon, 20, false));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 22, false));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 20, false));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 24, false));
        try std.testing.expectEqual(Nag.low, implementation.step(&mon, 20, false));
    }

    test "critical re-arms only past its margin" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.critical, implementation.step(&mon, 10, false));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 12, false));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 10, false));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 14, false));
        try std.testing.expectEqual(Nag.critical, implementation.step(&mon, 10, false));
    }

    test "charging is silent and re-arms both bands" {
        var mon = freshMonitor();
        _ = implementation.step(&mon, 4, false);
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 5, true));
        try std.testing.expect(!mon.low_raised);
        try std.testing.expect(!mon.critical_raised);
        try std.testing.expectEqual(Nag.critical, implementation.step(&mon, 5, false));
    }

    test "charging at a healthy SOC is also silent" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 90, true));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 2, true));
    }

    test "a full recovery then a fresh descent nags both bands again" {
        var mon = freshMonitor();
        try std.testing.expectEqual(Nag.critical, implementation.step(&mon, 6, false));
        try std.testing.expectEqual(Nag.none, implementation.step(&mon, 100, false));
        try std.testing.expectEqual(Nag.low, implementation.step(&mon, 20, false));
        try std.testing.expectEqual(Nag.critical, implementation.step(&mon, 10, false));
    }

    test "the low band holds while SOC sits inside the hysteresis band" {
        var mon = freshMonitor();
        _ = implementation.step(&mon, 20, false);
        var soc: u8 = 21;
        while (soc <= 23) : (soc += 1) {
            try std.testing.expectEqual(Nag.none, implementation.step(&mon, soc, false));
            try std.testing.expect(mon.low_raised);
        }
    }

    test "label covers every enumerator and the out-of-range fallback" {
        try std.testing.expectEqualStrings("OK", std.mem.span(implementation.label(0)));
        try std.testing.expectEqualStrings("LOW", std.mem.span(implementation.label(1)));
        try std.testing.expectEqualStrings("CRITICAL", std.mem.span(implementation.label(2)));
        try std.testing.expectEqualStrings("?", std.mem.span(implementation.label(3)));
        try std.testing.expectEqualStrings("?", std.mem.span(implementation.label(200)));
        try std.testing.expectEqualStrings("?", std.mem.span(implementation.label(255)));
    }

    test "monitor is two bytes with the C field order" {
        try std.testing.expectEqual(@as(usize, 2), @sizeOf(Monitor));
        try std.testing.expectEqual(@as(usize, 0), @offsetOf(Monitor, "low_raised"));
        try std.testing.expectEqual(@as(usize, 1), @offsetOf(Monitor, "critical_raised"));
    }

    test "every SOC from 0 to 255 is decided without a panic" {
        var soc: u9 = 0;
        while (soc <= 255) : (soc += 1) {
            var mon = freshMonitor();
            const nag = implementation.step(&mon, @intCast(soc), false);
            const expected: Nag = if (soc <= critical_pct)
                .critical
            else if (soc <= low_pct)
                .low
            else
                .none;
            try std.testing.expectEqual(expected, nag);
        }
    }
};
